// @ts-nocheck
import { NextResponse } from 'next/server';
import { requireAdmin } from '../../../../../lib/apiHelpers';
import { getDB, queryOne, saveDB } from '../../../../../lib/db';
import { auditSensitiveAction } from '../../../../../lib/auditHelpers';

function parseLoginLogTarget(rawId) {
  const s = String(rawId || '').trim();
  if (!s) return null;
  if (s.startsWith('rid:') || s.startsWith('ts:')) return null;
  return { byId: true, value: s };
}

function deleteLoginAuditSingle(db, target) {
  if (!target.byId) return 0;

  const auditLog = queryOne('SELECT id FROM login_audit_logs WHERE id = ?', [target.value]);
  if (auditLog) {
    db.run('DELETE FROM login_audit_logs WHERE id = ?', [target.value]);
    return 1;
  }

  const attemptLog = queryOne('SELECT id FROM login_attempt_logs WHERE id = ?', [target.value]);
  if (attemptLog) {
    db.run('DELETE FROM login_attempt_logs WHERE id = ?', [target.value]);
    return 1;
  }

  return 0;
}

export async function POST(request) {
  const auth = await requireAdmin(request);
  if (auth instanceof NextResponse) return auth;

  let body;
  try { body = await request.json(); } catch { body = {}; }

  // 批次刪除登入稽核紀錄必須帶明確確認參數，且單次上限 500 筆，避免無上限批次刪稽核。
  if (body?.confirm !== 'DELETE_LOGIN_AUDIT_LOGS') {
    return NextResponse.json({ error: '批次刪除登入紀錄需帶 confirm=DELETE_LOGIN_AUDIT_LOGS 確認參數' }, { status: 400 });
  }
  const rawIds = Array.isArray(body?.ids) ? body.ids : [];
  const ids = [...new Set(rawIds.map((id) => String(id ?? '').trim()).filter(Boolean))];
  if (ids.length === 0) return NextResponse.json({ error: '請選擇要刪除的紀錄' }, { status: 400 });
  if (ids.length > 500) return NextResponse.json({ error: '單次最多刪除 500 筆登入紀錄' }, { status: 400 });

  const db = getDB();
  let deleted = 0;
  for (const rawId of ids) {
    const target = parseLoginLogTarget(rawId);
    if (!target) continue;
    deleted += deleteLoginAuditSingle(db, target);
  }
  saveDB();

  // 敏感操作：批次刪除登入紀錄。
  auditSensitiveAction(request, auth, {
    action: 'admin.login_audit.batch_delete',
    metadata: { requested_count: ids.length, deleted_count: deleted },
  });

  return NextResponse.json({ deleted });
}
