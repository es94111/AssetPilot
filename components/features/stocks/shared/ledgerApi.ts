import { apiFetch } from '@/lib/clientApi';

/** 固定在某一本帳本的讀寫。表單打開後就算換了帳本，也只會存到原本那一本。 */
export function ledgerApi(ledgerId: string) {
  const send = (method: string, url: string, body?: unknown) => apiFetch(url, {
    method, cache: 'no-store', body: body === undefined ? undefined : JSON.stringify(body),
    headers: { 'x-ledger-id': ledgerId, ...(body === undefined ? {} : { 'Content-Type': 'application/json' }) },
  });
  return {
    get: (url: string) => send('GET', url),
    post: (url: string, body: unknown) => send('POST', url, body),
    put: (url: string, body: unknown) => send('PUT', url, body),
    patch: (url: string) => send('PATCH', url),
    remove: (url: string) => send('DELETE', url),
    /** 讀清單。回應不是清單（例如中間的伺服器回了網頁）時當成讀取失敗，不能當成空的。 */
    async list<T>(url: string): Promise<T[]> {
      const rows = await send('GET', url);
      if (!Array.isArray(rows)) throw new Error('unexpected response');
      return rows as T[];
    },
  };
}
export type LedgerApi = ReturnType<typeof ledgerApi>;
