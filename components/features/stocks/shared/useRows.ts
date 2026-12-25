'use client';

import { useMemo } from 'react';
import { useHomeData } from '@/components/features/home/useHomeData';
import { asPortfolio } from './model';

/** 一塊讀好或讀不到的資料。value 是 null 而且沒有 error，就是還在讀。 */
export interface Source<T> { value: T | null; error: unknown; at: number; loading: boolean; reload: () => void }

/** 讀一塊資料並檢查格式。格式不對（例如中間的伺服器回了網頁）當成讀不到，不能當成空的。 */
export function useSource<T>(url: string | null, parse: (data: unknown) => T | null): Source<T> {
  const { data, error, loading, at, reload } = useHomeData<unknown>(url);
  const value = useMemo(() => (data === null ? null : parse(data)), [data, parse]);
  const odd = data !== null && value === null && !loading;
  return { value, error: error ?? (odd ? new Error('unexpected response') : null), at, loading, reload };
}

const asRows = (data: unknown) => (Array.isArray(data) ? data : null);
export const useRows = <T>(url: string | null) => useSource<T[]>(url, asRows as (data: unknown) => T[] | null);
export const usePortfolio = () => useSource('/api/stocks', asPortfolio);
