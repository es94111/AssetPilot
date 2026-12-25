'use client';

import { useSyncExternalStore } from 'react';
import { ApiResponseError, getActiveLedgerId, isNetworkError, notifyDataChanged } from '@/lib/clientApi';
import { ledgerApi } from '../shared/ledgerApi';
import { isRefused } from '../shared/saveOnce';

export type SyncResult =
  /** message 是伺服器自己寫的說明，例如還沒有交易。 */
  | { kind: 'done'; synced: number; skipped: number; review: number; issues: string[]; message: string }
  | { kind: 'refused'; message: string; forbidden: boolean }
  | { kind: 'offline' }
  /** 沒有收到結果。伺服器會繼續做完，不能說沒有同步。 */
  | { kind: 'unsure' };
interface State { busy: boolean; result: SyncResult | null }

/** 要好幾秒到幾分鐘，換到別的分頁也會繼續，回來還看得到結果。換帳本會重新載入整頁，不會看到別本的。 */
let state: State = { busy: false, result: null };
const listeners = new Set<() => void>();
const put = (next: State) => { state = next; listeners.forEach((listener) => listener()); };
const subscribe = (listener: () => void) => { listeners.add(listener); return () => { listeners.delete(listener); }; };
const START: State = state;

export const useDividendSync = () => useSyncExternalStore(subscribe, () => state, () => START);

export async function syncDividends() {
  if (state.busy) return;
  put({ busy: true, result: null });
  const connected = navigator.onLine !== false;
  let result: SyncResult;
  try {
    const reply = await ledgerApi(getActiveLedgerId()).post('/api/stock-dividends/sync', {});
    if (!Number.isFinite(reply?.synced)) throw new Error('unexpected response');
    const count = (value: unknown) => (Number.isFinite(value) ? Number(value) : 0);
    result = {
      kind: 'done', synced: reply.synced, skipped: count(reply.skipped), review: count(reply.needsReview),
      issues: Array.isArray(reply.errors) ? reply.errors.map(String) : [], message: typeof reply.message === 'string' ? reply.message : '',
    };
  } catch (error) {
    result = isRefused(error) ? { kind: 'refused', message: (error as Error).message, forbidden: (error as ApiResponseError).status === 403 }
      : isNetworkError(error) && !connected ? { kind: 'offline' } : { kind: 'unsure' };
  }
  put({ busy: false, result });
  notifyDataChanged('stocks');
}
