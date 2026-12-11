// lib/originCertDelete.ts — Origin 憑證／私鑰刪除範圍控制（單一事實來源）
//
// DELETE /api/admin/certs/origin 預設只刪憑證 server.pem，絕不連帶刪除私鑰
// server.key 或 CA cloudflare-origin-ca.pem（CA 有獨立端點 /origin/ca）。
// 私鑰刪除必須是獨立明確操作：target=key 且帶 confirm=DELETE_ORIGIN_KEY。
import fs from 'fs';
import path from 'path';

export const ORIGIN_KEY_DELETE_CONFIRM = 'DELETE_ORIGIN_KEY';

export type OriginCertDeleteTarget = 'cert' | 'key';

export type OriginCertDeleteResolution =
  | { ok: true; target: OriginCertDeleteTarget }
  | { ok: false; error: string };

/** 解析 DELETE /origin 的 target / confirm 查詢參數；不合法時 ok:false 且不得刪除任何檔案。 */
export function resolveOriginCertDeleteTarget(
  targetParam: string | null,
  confirmParam: string | null,
): OriginCertDeleteResolution {
  const target = targetParam === null || targetParam === '' ? 'cert' : targetParam;
  if (target === 'cert') return { ok: true, target: 'cert' };
  if (target === 'key') {
    if (confirmParam !== ORIGIN_KEY_DELETE_CONFIRM) {
      return { ok: false, error: '刪除 Origin 私鑰需帶 confirm=DELETE_ORIGIN_KEY 確認參數' };
    }
    return { ok: true, target: 'key' };
  }
  return { ok: false, error: 'target 必須為 cert 或 key' };
}

/** 目標檔案路徑：cert → server.pem、key → server.key。永遠不會指向 CA 檔案。 */
export function originCertTargetPath(sslBaseDir: string, target: OriginCertDeleteTarget): string {
  const fileName = target === 'key' ? 'server.key' : 'server.pem';
  // nosemgrep: javascript.lang.security.audit.path-traversal.path-join-resolve-traversal.path-join-resolve-traversal -- sslBaseDir 衍生自部署者設定的 SSL_PATH，非請求輸入；fileName 為 cert/key 列舉對應的固定常數
  return path.join(sslBaseDir, 'Origin Certificates', fileName);
}

/** 只刪除指定目標檔案（不存在視為已刪除）；不碰其他憑證、私鑰或 CA。 */
export function deleteOriginCertTarget(sslBaseDir: string, target: OriginCertDeleteTarget): boolean {
  const filePath = originCertTargetPath(sslBaseDir, target);
  try {
    if (!fs.existsSync(filePath)) return false;
    fs.unlinkSync(filePath);
    return true;
  } catch (_) {
    return false;
  }
}
