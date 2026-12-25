import { useEffect, useRef } from 'react';
import { notifyDataChanged } from '@/lib/clientApi';

const pages = new Set<() => void>();

/** 在這一頁記好、修改或復原一筆交易之後，用這個重新讀取。選好的月份與捲動位置都會留著。 */
export function useTransactionsChanged(reload: () => void) {
  const latest = useRef(reload);
  useEffect(() => { latest.current = reload; });
  useEffect(() => {
    const listener = () => latest.current();
    pages.add(listener);
    return () => { pages.delete(listener); };
  }, []);
}

/** 交易變了：通知全站，並更新目前的頁面。 */
export function announceTransactionsChanged() {
  notifyDataChanged('transactions');
  for (const reload of [...pages]) reload();
}
