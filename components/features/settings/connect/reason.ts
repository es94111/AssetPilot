/** 通知沒送到的原因，換成看得懂的話。伺服器存的是 HTTP 狀態碼或程式的英文訊息。 */
export type Reason = 'redirect' | 'refused' | 'missing' | 'rejected' | 'broken' | 'slow' | 'host' | 'private' | 'secret' | 'stopped' | 'certificate' | 'unreachable';

export function reasonOf(lastStatusCode: number | null, lastError: string): Reason {
  const code = lastStatusCode ?? 0;
  if (code >= 300 && code < 400) return 'redirect';
  if (code === 401 || code === 403) return 'refused';
  if (code === 404 || code === 410) return 'missing';
  if (code === 408 || lastError.includes('逾時')) return 'slow';
  if (code >= 400 && code < 500) return 'rejected';
  if (code >= 500) return 'broken';
  if (/停用|訂閱已不存在/.test(lastError)) return 'stopped';
  if (/密鑰/.test(lastError)) return 'secret';
  if (/非公開位址|投遞前驗證/.test(lastError)) return 'private';
  if (/無法解析/.test(lastError)) return 'host';
  if (/x509|certificate|tls/i.test(lastError)) return 'certificate';
  return 'unreachable';
}
