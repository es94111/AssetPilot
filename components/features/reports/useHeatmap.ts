'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { useTransactionsChanged } from '@/hooks/useTransactionsChanged';
import { DATA_CHANGED_EVENT } from '@/lib/clientApi';
import type { ReportRateInfo } from '@/types/api';
import type { Range } from './model';
import { readReport } from './useReport';

// 一年份的查詢較重，間隔比報表長；剛讀過也不會因為切回視窗再查一次。
const POLL_MS = 60_000, FOCUS_MS = 15_000;

export interface Series { daily: Record<string, number>; /** 伺服器算的合計，和報表相同，不受逐日捨入影響。 */ total: number }
export interface HeatmapData extends Range { key: string; expense: Series; income: Series; availableCurrencies?: string[]; currency?: ReportRateInfo }

/**
 * 一年的每日收支。range 往後推一天（跨日）時在背景更新，舊圖留著；換範圍或幣別才重新載入。
 * choice 是使用者選的範圍，用來分辨這兩種。
 */
export function useHeatmap(choice: string, { from, to }: Range, currency: string) {
  const key = `${choice}|${currency}`, query = `from=${from}&to=${to}&baseCurrency=${encodeURIComponent(currency)}`;
  const [state, setState] = useState<{ data: HeatmapData | null; error: unknown }>({ data: null, error: null });
  const request = useRef(0), inFlight = useRef<string | null>(null), readAt = useRef(0);

  const read = useCallback((polling = false) => {
    if (polling && inFlight.current === query) return;
    const current = ++request.current;
    inFlight.current = query;
    Promise.all([readReport(`/api/reports?type=expense&${query}`), readReport(`/api/reports?type=income&${query}`)]).then(
      ([expense, income]) => {
        if (current !== request.current) return;
        readAt.current = Date.now();
        const series = (report: typeof expense): Series => ({ daily: report.dailyMap ?? {}, total: Number(report.total) || 0 });
        setState({ data: { key, from, to, expense: series(expense), income: series(income), availableCurrencies: expense.availableCurrencies, currency: expense.currency }, error: null });
      },
      // 背景更新失敗時留著舊圖，下次再試。
      (error: unknown) => { if (current === request.current) setState((old) => (old.data?.key === key ? old : { data: null, error })); },
    ).finally(() => { if (current === request.current) inFlight.current = null; });
  }, [key, query, from, to]);

  useEffect(() => {
    read();
    return () => { request.current += 1; inFlight.current = null; };
  }, [read]);

  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const soon = useCallback(() => { clearTimeout(timer.current); timer.current = setTimeout(() => read(), 200); }, [read]);
  useEffect(() => () => clearTimeout(timer.current), []);
  useTransactionsChanged(soon);
  useEffect(() => {
    const poll = () => { if (document.visibilityState === 'visible') read(true); };
    const back = () => { if (Date.now() - readAt.current >= FOCUS_MS) poll(); };
    const interval = setInterval(poll, POLL_MS);
    window.addEventListener('focus', back);
    window.addEventListener('online', soon);
    window.addEventListener(DATA_CHANGED_EVENT, soon);
    document.addEventListener('visibilitychange', back);
    return () => {
      clearInterval(interval);
      window.removeEventListener('focus', back);
      window.removeEventListener('online', soon);
      window.removeEventListener(DATA_CHANGED_EVENT, soon);
      document.removeEventListener('visibilitychange', back);
    };
  }, [read, soon]);

  const retry = useCallback(() => { setState({ data: null, error: null }); read(); }, [read]);
  // 只畫和目前選擇、幣別相符的資料。
  return { data: state.data?.key === key ? state.data : null, error: state.error, retry };
}
