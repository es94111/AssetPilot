'use client';

import { useSearchParams } from 'next/navigation';
import { useCallback, useMemo } from 'react';
import { REPORT_BASE_CURRENCY_DEFAULT, resolveReportBaseCurrency } from '@/lib/reportCurrency';
import { changeUrl } from '../transactions/list/urlState';
import { isPeriod, type Kind, type Period } from './model';

/** category 是預設：每日或每月由期間決定。trend 每月、daily 每日，是以前就有的網址。 */
export type ReportTab = 'category' | 'trend' | 'daily' | 'heatmap';
export interface ReportParams { tab: ReportTab; period: Period; kind: Kind; from: string; to: string; currency: string }

/** 報表的條件都在網址上：tab、period、type、from、to、baseCurrency。首頁與舊書籤用同一組，不能改名稱。 */
function readParams(query: URLSearchParams): ReportParams {
  const tab = query.get('tab'), period = query.get('period');
  return {
    tab: tab === 'trend' || tab === 'daily' || tab === 'heatmap' ? tab : 'category',
    period: isPeriod(period) ? period : 'thisMonth',
    kind: query.get('type') === 'income' ? 'income' : 'expense',
    from: query.get('from') ?? '',
    to: query.get('to') ?? '',
    currency: resolveReportBaseCurrency(query.get('baseCurrency')) || REPORT_BASE_CURRENCY_DEFAULT,
  };
}

export function useReportUrl() {
  const text = useSearchParams().toString();
  const params = useMemo(() => readParams(new URLSearchParams(text)), [text]);
  const setParams = useCallback((patch: Partial<ReportParams>) => changeUrl((query) => {
    const next = { ...readParams(query), ...patch };
    query.set('tab', next.tab);
    query.set('period', next.period);
    query.set('type', next.kind);
    for (const side of ['from', 'to'] as const) {
      if (next.period === 'custom' && next[side]) query.set(side, next[side]);
      else query.delete(side);
    }
    if (next.currency === REPORT_BASE_CURRENCY_DEFAULT) query.delete('baseCurrency');
    else query.set('baseCurrency', next.currency);
  }, {}), []);
  return { params, setParams };
}
