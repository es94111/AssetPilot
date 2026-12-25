import { ApiResponseError, badReply, errorText, loginUrl } from '@/lib/clientApi';
import { NotSent } from '../accounts/save';
import type { RowError } from './types';

/** 檔案裡有看不懂的列，整份都沒有比對。 */
export class BadRows extends Error {
  constructor(message: string, readonly rows: RowError[]) { super(message); }
}

/** 送出明細。不用 apiPost，因為要拿到每一列哪裡不對，那裡只留下一句說明。 */
export async function sendStatement(body: unknown, ledgerId: string): Promise<string> {
  if (navigator.onLine === false) throw new NotSent();
  const res = await fetch('/api/reconciliation/import', {
    method: 'POST', credentials: 'include', headers: { 'Content-Type': 'application/json', ...(ledgerId && { 'x-ledger-id': ledgerId }) }, body: JSON.stringify(body),
  });
  if (res.status === 401) { window.location.href = loginUrl(); throw new ApiResponseError(401, ''); }
  const data = await res.json().catch(() => undefined);
  if (!res.ok) {
    if (Array.isArray(data?.errors) && data.errors.length) throw new BadRows(errorText(data, res.status), data.errors);
    throw new ApiResponseError(res.status, errorText(data ?? {}, res.status), String(data?.code || data?.error || ''));
  }
  if (typeof data?.sessionId !== 'string') throw badReply();
  return data.sessionId;
}
