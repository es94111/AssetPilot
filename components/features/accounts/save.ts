import { apiFetch, apiGet, ApiResponseError, isNetworkError } from '@/lib/clientApi';

/** 伺服器說成功，內容卻不是我們要的。多半是公共 Wi-Fi 的登入頁，不能當成已經存好。 */
export class OddReply extends Error {}

/** 送出後不知道伺服器有沒有做完。4xx 是看過內容後拒絕，確定沒有做。 */
export const isUncertain = (error: unknown) => isNetworkError(error) || error instanceof OddReply || (error instanceof ApiResponseError && (error.status >= 500 || error.status === 408));
export const isConflict = (error: unknown) => error instanceof ApiResponseError && error.status === 409;
export const isGone = (error: unknown) => error instanceof ApiResponseError && error.status === 404;

/** 瀏覽器說沒有網路，所以根本沒有送出。 */
export class NotSent extends Error {}

/**
 * 寫入。帳本在打開表單時就固定，之後換了帳本也只會存到原本那一本。
 * good 檢查回應的內容，不對就丟出 OddReply。
 */
export async function write<T>(method: 'POST' | 'PUT' | 'PATCH' | 'DELETE', url: string, body: unknown, ledgerId: string, good: (reply: any) => boolean): Promise<T> {
  if (navigator.onLine === false) throw new NotSent();
  const reply = await apiFetch(url, {
    method,
    headers: { 'Content-Type': 'application/json', ...(ledgerId && { 'x-ledger-id': ledgerId }) },
    ...(body !== undefined && { body: JSON.stringify(body) }),
  });
  if (!good(reply)) throw new OddReply();
  return reply as T;
}

/** 讀取固定的那一本帳本。 */
export const readFrom = (url: string, ledgerId: string) => apiFetch(url, { cache: 'no-store', headers: ledgerId ? { 'x-ledger-id': ledgerId } : {} });

/** 剛斷線時，伺服器可能還在處理，等一下再問才準。 */
export const settle = () => new Promise((resolve) => { setTimeout(resolve, 1200); });

/**
 * 這個帳戶有幾筆交易。伺服器把一筆轉帳的兩邊各算一次，交易頁只列一次，所以筆數用交易頁的算法。
 * 能不能刪、能不能換幣別仍然看伺服器的數字。
 */
export async function transactionsOf(accountId: string): Promise<number> {
  const id = encodeURIComponent(accountId);
  const { referenceCount } = await apiGet(`/api/accounts/${id}`);
  if (!Number(referenceCount)) return 0;
  const list = await apiGet(`/api/transactions?page=1&limit=1&mergeTransfers=1&accountId=${id}`).catch(() => null);
  return Number(list?.total) || Number(referenceCount);
}
