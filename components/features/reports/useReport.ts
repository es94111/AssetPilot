'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { useTransactionsChanged } from '@/hooks/useTransactionsChanged';
import { apiFetch, ApiResponseError, DATA_CHANGED_EVENT, TIMEOUT_MS } from '@/lib/clientApi';
import { categoryMoves, comparableTotal, mainReason, recordedAfter, type Kind, type Range, type ReportData } from './model';

export interface Query extends Range { kind: Kind; currency: string }
export interface View { query: Query; data: ReportData; /** 只算到比較的那一天為止的本期。沒有先記好的收支時就是 data。 */ aligned: ReportData | null; at: number }

/** 結論說的「主要是哪一類」。結論和下面的清單用同一個，才對得起來。 */
export function reasonOf({ query, data: { comparison }, data, aligned }: View): string | null {
  const change = comparison ? comparableTotal(data, query, comparison.through) - comparison.total : 0;
  return comparison && aligned && change ? mainReason(change, categoryMoves(aligned.categoryBreakdown, comparison)) : null;
}

/** 讀報表。太久沒有回應就當成連不上，才不會一直轉圈，之後的更新也不會被它卡住。 */
export async function readReport(path: string): Promise<ReportData> {
  try {
    return await apiFetch(path, { cache: 'no-store', signal: AbortSignal.timeout(TIMEOUT_MS) });
  } catch (error) {
    if ((error as Error)?.name === 'TimeoutError' || (error as Error)?.name === 'AbortError') throw new TypeError('伺服器沒有回應');
    throw error;
  }
}
const path = ({ kind, from, currency }: Query, to: string, compare = false) =>
  `/api/reports?type=${kind}&from=${from}&to=${to}${compare ? '&compare=1' : ''}&baseCurrency=${encodeURIComponent(currency)}`;
/** 分得出是不是同一組條件。 */
const keyOf = (query: Query) => path(query, query.to, true);

async function load(query: Query): Promise<View> {
  const data = await readReport(path(query, query.to, true));
  const through = data.comparison?.through;
  // 期間裡有先記到未來的收支：分類要另外讀一次只到今天的，才是同樣長的一段。
  const aligned = through && recordedAfter(data, query, through) ? await readReport(path(query, through)).catch(() => null) : data;
  return { query, data, aligned, at: Date.now() };
}

const POLL_MS = 10_000;

/**
 * 報表的資料。每 10 秒、回到這個分頁、記好一筆之後自己更新，舊的內容留著；換條件時也留著舊的，直到新的讀好。
 * query 是 null 時不讀（還不知道今天是哪一天，或正在看熱力圖）。
 */
export function useReport(query: Query | null) {
  const key = query && keyOf(query);
  const [state, setState] = useState<{ view: View | null; error: unknown; errorKey: string | null }>({ view: null, error: null, errorKey: null });
  const latest = useRef(query);
  latest.current = query;
  const request = useRef(0);
  const inFlight = useRef<string | null>(null);

  const read = useCallback((polling = false) => {
    const wanted = latest.current;
    if (!wanted) return;
    const wantedKey = keyOf(wanted);
    // 上一次的更新還沒回來就不再送，慢的伺服器才等得到結果。
    if (polling && inFlight.current === wantedKey) return;
    const current = ++request.current;
    inFlight.current = wantedKey;
    load(wanted).then(
      (view) => { if (current === request.current) setState({ view, error: null, errorKey: null }); },
      (error: unknown) => {
        if (current !== request.current) return;
        // 沒有權限或帳本已經不在，之前的內容也不能再看。
        const refused = error instanceof ApiResponseError && [401, 403, 404].includes(error.status);
        setState((old) => ({ view: refused ? null : old.view, error, errorKey: wantedKey }));
      },
    ).finally(() => { if (current === request.current) inFlight.current = null; });
  }, []);

  useEffect(() => {
    if (key) read();
    return () => { request.current += 1; inFlight.current = null; };
  }, [key, read]);

  const active = key !== null;
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  // 記好一筆會通知兩次，離線補送會連續通知好幾次，合成一次。
  const soon = useCallback(() => { clearTimeout(timer.current); timer.current = setTimeout(() => read(), 200); }, [read]);
  useEffect(() => () => clearTimeout(timer.current), []);
  useTransactionsChanged(soon);
  useEffect(() => {
    if (!active) return;
    const visible = () => { if (document.visibilityState === 'visible') read(true); };
    const poll = setInterval(visible, POLL_MS);
    window.addEventListener('focus', visible);
    window.addEventListener('online', soon);
    window.addEventListener(DATA_CHANGED_EVENT, soon);
    document.addEventListener('visibilitychange', visible);
    return () => {
      clearInterval(poll);
      window.removeEventListener('focus', visible);
      window.removeEventListener('online', soon);
      window.removeEventListener(DATA_CHANGED_EVENT, soon);
      document.removeEventListener('visibilitychange', visible);
    };
  }, [active, read, soon]);

  const { view } = state;
  const same = view !== null && keyOf(view.query) === key;
  const retry = useCallback(() => { setState((old) => ({ ...old, error: null, errorKey: null })); read(); }, [read]);
  return {
    view,
    /** 畫面上的還是換條件以前的內容。 */
    stale: view !== null && !same,
    error: state.errorKey === key ? state.error : null,
    /** 換了條件卻讀不到：舊的內容不是他要的，不能留著。 */
    failed: state.error !== null && state.errorKey === key && !same,
    retry,
  };
}
