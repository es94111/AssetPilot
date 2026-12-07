import { NextResponse } from 'next/server';
import { requireSuperAdmin } from '../../../../lib/apiHelpers';
import { auditSensitiveAction } from '../../../../lib/auditHelpers';
import { BACKUP_NO_STORE, noStoreBackupResponse } from '../../../../lib/backupRequests';
import { parseResticBackupSettings } from '../../../../lib/resticBackupPolicy';
import { ResticBackupError } from '../../../../lib/resticBackupRepository';
import { getResticBackupStatus, requestResticBackup, saveResticBackupSettings } from '../../../../lib/resticBackupScheduler';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

function response(body: unknown, status = 200) {
  return NextResponse.json(body, { status, headers: BACKUP_NO_STORE });
}

function failure(error: unknown) {
  if (error instanceof ResticBackupError) {
    if (error.code === 'backup_in_progress') return response({ code: error.code, error: '已有備份等待或執行中。' }, 409);
    if (error.code === 'repository_not_configured') return response({ code: error.code, error: '請先在部署環境設定 Restic 備份庫。' }, 503);
    if (error.code === 'database_session_required') return response({ code: error.code, error: '請設定 PostgreSQL 的維護連線。' }, 503);
  }
  console.warn('[restic-backup] admin_request_failed');
  return response({ code: 'backup_request_failed', error: '無法完成備份管理操作。' }, 500);
}

export async function GET(request: Request) {
  const auth = await requireSuperAdmin(request);
  if (auth instanceof NextResponse) return noStoreBackupResponse(auth);
  try { return response(getResticBackupStatus()); }
  catch (error) { return failure(error); }
}

export async function PUT(request: Request) {
  const auth = await requireSuperAdmin(request);
  if (auth instanceof NextResponse) return noStoreBackupResponse(auth);
  const settings = parseResticBackupSettings(await request.json().catch(() => null));
  if (!settings) return response({ code: 'invalid_settings', error: '備份條件無效，至少須保留 8 份快照。' }, 400);
  try {
    saveResticBackupSettings(settings);
    auditSensitiveAction(request, auth, { action: 'restic_backup_settings_update', metadata: { ...settings } });
    return response(getResticBackupStatus());
  } catch (error) { return failure(error); }
}

export async function POST(request: Request) {
  const auth = await requireSuperAdmin(request);
  if (auth instanceof NextResponse) return noStoreBackupResponse(auth);
  try {
    const id = requestResticBackup();
    auditSensitiveAction(request, auth, { action: 'restic_backup_requested', metadata: { runId: id } });
    return response({ id, status: 'queued' }, 202);
  } catch (error) { return failure(error); }
}
