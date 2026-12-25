'use client';

import { useMemo } from 'react';
import { useHomeData } from '@/components/features/home/useHomeData';
import type { Dividend, Trade } from '../shared/model';

/** 一檔股票的買賣與股利紀錄。回應不是清單時當成讀取失敗。 */
export function useRecords(stockId: string | null) {
  const query = stockId ? `?stockId=${encodeURIComponent(stockId)}` : '';
  const trades = useHomeData<Trade[]>(stockId ? `/api/stock-transactions${query}` : null);
  const dividends = useHomeData<Dividend[]>(stockId ? `/api/stock-dividends${query}` : null);
  return useMemo(() => {
    const ready = Array.isArray(trades.data) && Array.isArray(dividends.data);
    const odd = [trades, dividends].some((part) => part.data && !Array.isArray(part.data));
    return {
      records: ready ? { trades: trades.data as Trade[], dividends: dividends.data as Dividend[] } : null,
      error: ready ? null : trades.error ?? dividends.error ?? (odd ? new Error('unexpected response') : null),
      reload: () => { trades.reload(); dividends.reload(); },
    };
  }, [trades.data, trades.error, trades.reload, dividends.data, dividends.error, dividends.reload]); // eslint-disable-line react-hooks/exhaustive-deps -- 只看內容
}
export type Records = ReturnType<typeof useRecords>;
