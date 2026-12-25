'use client';

import { useSearchParams } from 'next/navigation';
import { useCallback, useEffect, useMemo, useState } from 'react';
import { changeUrl } from '@/components/features/transactions/list/urlState';
import type { RecordFilter } from './records';

/** 篩選與看法記在網址，重新整理、分享、按返回都還在。改的時候取代同一筆瀏覽紀錄。 */
export function useUrlState() {
  const params = useSearchParams();
  const set = useCallback((patch: Record<string, string>) => {
    // 手機的篩選在面板裡選，面板關閉時會退回它自己那一筆。拿掉 uiSheet 的記號，剛選的條件才不會跟著被退掉。
    changeUrl((search) => { for (const [key, value] of Object.entries(patch)) { if (value) search.set(key, value); else search.delete(key); } }, {});
  }, []);
  return [params, set] as const;
}

const DATE = /^\d{4}-\d{2}-\d{2}$/;
const date = (value: string | null) => (value && DATE.test(value) ? value : '');

/** 搜尋、哪一檔、日期。參數名稱沿用舊的（stockId、dateFrom、dateTo），舊書籤不會壞。改了條件就回到第一頁。 */
export function useRecordFilter() {
  const [params, set] = useUrlState();
  const [q, stockId, from, to] = [params.get('q') ?? '', params.get('stockId') ?? '', date(params.get('dateFrom')), date(params.get('dateTo'))];
  const filter = useMemo((): RecordFilter => ({ keyword: q, stockId, from, to }), [q, stockId, from, to]);
  const change = useCallback((patch: Partial<RecordFilter>) => set({
    ...(patch.keyword !== undefined && { q: patch.keyword }), ...(patch.stockId !== undefined && { stockId: patch.stockId }),
    ...(patch.from !== undefined && { dateFrom: patch.from }), ...(patch.to !== undefined && { dateTo: patch.to }), page: '',
  }), [set]);
  return { params, set, filter, change };
}

/** 停下來 300 毫秒才送出。注音選字中的內容不算。 */
export function useTyping(value: string, send: (value: string) => void) {
  const [draft, setDraft] = useState(value);
  const [sent, setSent] = useState(value);
  const [composing, setComposing] = useState(false);
  // 從別處改了（返回、清除篩選），輸入框要跟著變。
  if (value !== sent) { setSent(value); setDraft(value); }
  useEffect(() => {
    if (composing || draft === sent) return;
    const timer = setTimeout(() => { setSent(draft); send(draft); }, draft ? 300 : 0);
    return () => clearTimeout(timer);
  }, [draft, sent, composing, send]);
  return { value: draft, onChange: setDraft, onCompositionStart: () => setComposing(true), onCompositionEnd: () => setComposing(false) };
}
