'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { apiGet, ApiResponseError, DATA_CHANGED_EVENT, getActiveLedgerId } from '@/lib/clientApi';
import { lastVerifiedUserId, OFFLINE_QUEUE_AUTH_SIGNAL } from '@/lib/clientOfflineQueue';
import { forgetAccounts, readAccounts } from '@/lib/referenceData';

/**
 * 首頁每一塊最後一次讀到的內容。離線、伺服器沒有回應或回到首頁時先用它。
 * 只放在記憶體：登出、換帳本、重新整理都會重新載入網頁，內容就跟著消失，不會留在共用的電腦裡。
 */
interface Entry { owner: string; ledger: string; data: unknown; at: number; started: number }
const memory = new Map<string, Entry>();
if (typeof window !== 'undefined') {
  // 其他分頁登出或換人登入。
  window.addEventListener('storage', (event) => { if (event.key === OFFLINE_QUEUE_AUTH_SIGNAL) { memory.clear(); forgetAccounts(); } });
}

export interface Loaded<T> {
  data: T | null;
  /** 最近一次讀取失敗的原因。有 data 時代表畫面是之前的內容。 */
  error: unknown;
  loading: boolean;
  /** data 是什麼時候讀到的。 */
  at: number;
  /** 讀到 data 的那次請求什麼時候送出。 */
  started: number;
  /** 還沒重新讀過，是上次離開首頁前的內容。 */
  recalled: boolean;
}
interface State<T> extends Loaded<T> { url: string | null }

function recall<T>(url: string | null): State<T> {
  const entry = url ? memory.get(url) : undefined;
  const mine = entry && entry.owner === lastVerifiedUserId() && entry.ledger === getActiveLedgerId() ? entry : null;
  return { url, data: (mine?.data ?? null) as T | null, error: null, loading: url !== null, at: mine?.at ?? 0, started: mine?.started ?? 0, recalled: Boolean(mine) };
}

/** 回到這個分頁時，內容超過這個時間就重新讀取。 */
const STALE_MS = 60_000;

/** 讀取首頁的一塊內容。url 是 null 時不讀。記帳、刪除、離線補送與恢復連線後會自動更新。 */
export function useHomeData<T>(url: string | null): Loaded<T> & { reload: () => void } {
  const userId = useCurrentUser().user?.id;
  const [state, setState] = useState<State<T>>(() => recall<T>(url));
  const shown = state.url === url ? state : recall<T>(url);
  const request = useRef(0);
  const at = useRef(0);

  const reload = useCallback(() => {
    const current = ++request.current;
    const started = Date.now();
    setState((old) => ({ ...(old.url === url ? old : recall<T>(url)), loading: url !== null }));
    if (!url) return;
    // 帳戶和記一筆的表單共用同一次讀取。
    (url === '/api/accounts' ? readAccounts('page', getActiveLedgerId(), lastVerifiedUserId()) : apiGet(url)).then(
      (data: T) => { if (current === request.current) setState({ url, data, error: null, loading: false, at: Date.now(), started, recalled: false }); },
      (error: unknown) => {
        if (current !== request.current) return;
        // 沒有權限或帳本已經不在，之前的內容也不能再看。連不上或伺服器出錯才留著。
        const refused = error instanceof ApiResponseError && [401, 403, 404].includes(error.status);
        if (refused) memory.delete(url);
        setState((old) => ({ ...old, data: refused ? null : old.data, error, loading: false }));
      },
    );
  }, [url]);

  useEffect(() => {
    reload();
    return () => { request.current += 1; };
  }, [reload]);

  // 確認是誰的內容才記下來。
  useEffect(() => {
    at.current = state.at;
    if (userId && state.url && state.data && !state.recalled) {
      memory.set(state.url, { owner: userId, ledger: getActiveLedgerId(), data: state.data, at: state.at, started: state.started });
    }
  }, [state, userId]);

  useEffect(() => {
    if (!url) return;
    let timer = 0;
    // 離線補送會連續通知好幾次，合成一次讀取。
    const soon = () => { window.clearTimeout(timer); timer = window.setTimeout(reload, 200); };
    const onVisible = () => { if (document.visibilityState === 'visible' && Date.now() - at.current > STALE_MS) soon(); };
    window.addEventListener(DATA_CHANGED_EVENT, soon);
    window.addEventListener('online', soon);
    document.addEventListener('visibilitychange', onVisible);
    return () => {
      window.clearTimeout(timer);
      window.removeEventListener(DATA_CHANGED_EVENT, soon);
      window.removeEventListener('online', soon);
      document.removeEventListener('visibilitychange', onVisible);
    };
  }, [reload, url]);

  return { ...shown, reload };
}
