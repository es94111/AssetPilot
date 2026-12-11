// @ts-nocheck
import { NextResponse } from 'next/server';
import { requireAdmin } from '../../../../lib/apiHelpers';
import { getDB, saveDB } from '../../../../lib/db';
import { getSystemSettings, parseAllowedRegistrationEmails, parseIpAllowlist } from '../../../../lib/loginHelpers';
import { auditSensitiveAction } from '../../../../lib/auditHelpers';
import { parseSystemSettingsUpdate } from '../../../../lib/adminSafeUpdates';

export async function GET(request) {
  const auth = await requireAdmin(request);
  if (auth instanceof NextResponse) return auth;

  const settings = getSystemSettings();
  return NextResponse.json(settings);
}

export async function PUT(request) {
  const auth = await requireAdmin(request);
  if (auth instanceof NextResponse) return auth;

  let body;
  try { body = await request.json(); } catch { body = null; }

  // 部分更新：只更新 body 明確提供的欄位。省略 publicRegistration／允許清單／
  // IP 白名單時保留原值，絕不重置為關閉註冊或清空清單；型別錯誤或空 body 回 400 且不寫入。
  const parsed = parseSystemSettingsUpdate(body);
  if (!parsed.ok) {
    return NextResponse.json({ error: parsed.error }, { status: 400 });
  }
  const updates = parsed.updates;

  // 變更前快照，用於稽核「哪些設定被改動」。
  const before = getSystemSettings();

  const columnValues = {
    publicRegistration: ['public_registration', updates.publicRegistration ? 1 : 0],
    allowedRegistrationEmails: [
      'allowed_registration_emails',
      updates.allowedRegistrationEmails === undefined
        ? undefined
        : parseAllowedRegistrationEmails(updates.allowedRegistrationEmails).join('\n'),
    ],
    adminIpAllowlist: [
      'admin_ip_allowlist',
      updates.adminIpAllowlist === undefined
        ? undefined
        : parseIpAllowlist(updates.adminIpAllowlist).join('\n'),
    ],
    routeAuditMode: ['route_audit_mode', updates.routeAuditMode],
    transactionPhotoStorage: ['transaction_photo_storage', updates.transactionPhotoStorage],
    transactionPhotoMaxBytes: ['transaction_photo_max_bytes', updates.transactionPhotoMaxBytes],
    stockAutoUpdateEnabled: [
      'stock_auto_update_enabled',
      updates.stockAutoUpdateEnabled === undefined ? undefined : updates.stockAutoUpdateEnabled ? 1 : 0,
    ],
    stockAutoUpdateIntervalMin: ['stock_auto_update_interval_min', updates.stockAutoUpdateIntervalMin],
  };

  const fields = [];
  const values = [];
  for (const field of parsed.providedFields) {
    const [column, value] = columnValues[field];
    fields.push(`${column} = ?`);
    values.push(value);
  }
  fields.push('updated_at = ?', 'updated_by = ?');
  values.push(Date.now(), auth.userId);

  const db = getDB();
  db.run(`UPDATE system_settings SET ${fields.join(', ')} WHERE id = 1`, values);
  saveDB();

  const currentSettings = getSystemSettings();

  // 敏感操作：變更系統設定。只記實際變更的欄位（不含敏感值內容，僅欄位名稱）。
  const changed = parsed.providedFields.filter((field) => {
    const beforeValue = before[field];
    const afterValue = currentSettings[field];
    if (Array.isArray(beforeValue) && Array.isArray(afterValue)) {
      return beforeValue.join('\n') !== afterValue.join('\n');
    }
    return beforeValue !== afterValue;
  });
  if (changed.length > 0) {
    auditSensitiveAction(request, auth, {
      action: 'admin.system_settings.update',
      metadata: { changed_fields: changed.join(', ') },
    });
  }
  return NextResponse.json({
    success: true,
    publicRegistration: currentSettings.publicRegistration,
    allowedRegistrationEmails: currentSettings.allowedRegistrationEmails,
    adminIpAllowlist: currentSettings.adminIpAllowlist,
    routeAuditMode: currentSettings.routeAuditMode,
    transactionPhotoStorage: currentSettings.transactionPhotoStorage,
    transactionPhotoMaxBytes: currentSettings.transactionPhotoMaxBytes,
    stockAutoUpdateEnabled: currentSettings.stockAutoUpdateEnabled,
    stockAutoUpdateIntervalMin: currentSettings.stockAutoUpdateIntervalMin,
  });
}
