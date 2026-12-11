// @ts-nocheck
import { NextResponse } from 'next/server';
import { requireAdmin } from '../../../../../lib/apiHelpers';
import { getDB, queryOne, saveDB } from '../../../../../lib/db';
import { auditSensitiveAction } from '../../../../../lib/auditHelpers';
import { AUDIT_PURGE_CONFIRM, parseAuditRetention, purgeExpiredAuditLogs } from '../../../../../lib/auditRetention';

// 只清除超過保留天數（system_settings.audit_log_retention_days）的逾期稽核紀錄，
// 永遠不刪保留期內的紀錄；forever 時不刪任何紀錄。
// 必須帶明確確認參數 { confirm: 'PURGE_EXPIRED_AUDIT_LOGS' }，缺失/錯誤回 400 且不刪。
export async function POST(request) {
  const auth = await requireAdmin(request);
  if (auth instanceof NextResponse) return auth;

  let body;
  try { body = await request.json(); } catch { body = {}; }
  if (body?.confirm !== AUDIT_PURGE_CONFIRM) {
    return NextResponse.json(
      { error: `清除逾期稽核紀錄需帶 confirm=${AUDIT_PURGE_CONFIRM} 確認參數` },
      { status: 400 },
    );
  }

  try {
    const row = queryOne('SELECT audit_log_retention_days FROM system_settings WHERE id = 1');
    const parsed = parseAuditRetention(row?.audit_log_retention_days);
    if (!parsed.ok) {
      // 設定值無效時採最保守：不刪任何紀錄並回錯誤，避免誤刪稽核軌跡。
      return NextResponse.json(
        { error: '稽核保留天數設定值無效，未刪除任何紀錄，請先修正保留設定' },
        { status: 400 },
      );
    }
    const result = purgeExpiredAuditLogs(getDB(), row?.audit_log_retention_days);
    saveDB();
    // 敏感操作：清除逾期稽核紀錄。於刪除後寫入，此筆紀錄在保留期內、必須留存。
    auditSensitiveAction(request, auth, {
      action: 'admin.audit.purge',
      metadata: {
        deleted_count: result.deleted,
        retention_days: result.retentionDays,
        cutoff: result.cutoff,
      },
    });
    saveDB();
    return NextResponse.json({
      ok: true,
      deleted: result.deleted,
      retention_days: result.retentionDays,
      cutoff: result.cutoff,
    });
  } catch (e) {
    console.error('purge audit-log failed', e);
    return NextResponse.json({ error: '清除逾期稽核紀錄失敗', message: String(e?.message || e) }, { status: 500 });
  }
}
