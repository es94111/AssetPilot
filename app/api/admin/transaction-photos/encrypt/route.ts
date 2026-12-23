import { NextRequest, NextResponse } from 'next/server';
import { requireAdmin } from '@/lib/apiHelpers';
import { auditActor, writeOperationAudit } from '@/lib/auditHelpers';
import { getRequestIpFromHeaders } from '@/lib/loginHelpers';
import { encryptExistingPhotos } from '@/lib/transactionAttachments';
import { withDatabaseRestoreLock } from '@/lib/databaseBackups';
import { BackupInputError } from '@/lib/backupRequests';

export const runtime = 'nodejs';
export const maxDuration = 300;

function requestMeta(request: NextRequest) {
  return {
    ipAddress: getRequestIpFromHeaders(request.headers),
    userAgent: request.headers.get('user-agent') || '',
  };
}

// 批次將既有明文交易憑證照片就地加密（本機與 S3）。需先設定 PHOTO_MASTER_KEY。僅管理員可用。
export async function POST(request: NextRequest) {
  const auth = await requireAdmin(request);
  if (auth instanceof NextResponse) return auth;

  try {
    const result = await withDatabaseRestoreLock(encryptExistingPhotos);
    if (!result.enabled) {
      return NextResponse.json(
        { error: '尚未設定 PHOTO_MASTER_KEY，無法加密照片', ...result },
        { status: 400 }
      );
    }
    writeOperationAudit({
      ...auditActor(auth),
      role: 'admin',
      action: 'encrypt_transaction_photos',
      result: 'success',
      isAdminOperation: true,
      ...requestMeta(request),
      metadata: {
        // 對映稽核白名單鍵：rows=本次加密張數、skipped=已加密+略過、errors=失敗。
        rows: result.encrypted,
        skipped: result.alreadyEncrypted + result.skipped,
        errors: result.failed,
      },
    });
    return NextResponse.json(result);
  } catch (e) {
    if (e instanceof BackupInputError && e.code === 'restore_in_progress') {
      return NextResponse.json({ error: '資料庫備份、還原或照片維護中，請稍後再試。' }, { status: 409 });
    }
    writeOperationAudit({
      ...auditActor(auth),
      role: 'admin',
      action: 'encrypt_transaction_photos',
      result: 'failed',
      isAdminOperation: true,
      ...requestMeta(request),
      metadata: { failure_reason: String((e as Error)?.message || e).slice(0, 200) },
    });
    return NextResponse.json({ error: (e as Error)?.message || '照片加密失敗' }, { status: 500 });
  }
}
