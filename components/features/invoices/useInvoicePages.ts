'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { apiGet, DATA_CHANGED_EVENT } from '@/lib/clientApi';
import type { InvoiceBindingStatus, InvoiceList, InvoiceSummary } from '@/types/api';
import { isPending } from './model';

/** 伺服器一次最多給 100 張。 */
const PAGE = 100;

interface Loaded {
  invoices: InvoiceSummary[];
  counts: InvoiceList['counts'];
  pages: number;
  /** 全部讀完了，或已經讀到指定的日期以前。 */
  more: boolean;
}

/**
 * 一種狀態的發票，由新到舊。until 是要一路讀到哪一天（空字串是全部讀完，null 是只讀第一頁）：
 * 伺服器不能搜尋也不能依期別篩選，要找的時候得先讀進來，還沒讀完時由畫面說明。
 */
export function useInvoicePages(status: InvoiceBindingStatus | 'all', until: string | null, enabled: boolean) {
  const [data, setData] = useState<Loaded | null>(null);
  const [error, setError] = useState<unknown>(null);
  const [loading, setLoading] = useState(enabled);
  const request = useRef(0);
  const current = useRef<Loaded | null>(null);
  const goal = useRef(until);
  goal.current = until;

  const put = useCallback((next: Loaded) => { current.current = next; setData(next); }, []);
  const fetchPage = useCallback((page: number): Promise<InvoiceList> => apiGet(
    `/api/invoices?page=${page}&limit=${PAGE}${status === 'all' ? '' : `&bindingStatus=${status}`}`,
  ), [status]);

  /** 從 from 接著讀。重新讀取時先在旁邊讀好同樣的頁數，再一次換上，清單才不會縮短又變長。 */
  const read = useCallback(async (from: Loaded | null, wanted: number) => {
    const id = ++request.current;
    let held = from;
    setLoading(true);
    setError(null);
    try {
      for (;;) {
        const enough = held && held.pages >= wanted && (goal.current === null || (goal.current !== '' && (held.invoices.at(-1)?.issueDate ?? '') < goal.current));
        if (held && (!held.more || enough)) break;
        const page: InvoiceList = await fetchPage((held?.pages ?? 0) + 1);
        if (id !== request.current) return;
        const total = status === 'all' ? page.counts.total : page.counts[status];
        const before = status === 'all' ? held?.counts.total : held?.counts[status];
        // 讀到一半有發票換了狀態，頁與頁之間會錯開，從頭再讀才不會漏。
        if (held && before !== total) { held = null; continue; }
        const known = new Set(held?.invoices.map((invoice) => invoice.id));
        const pages: number = (held?.pages ?? 0) + 1;
        held = {
          invoices: [...(held?.invoices ?? []), ...page.invoices.filter((invoice) => !known.has(invoice.id))],
          counts: page.counts, pages, more: page.invoices.length > 0 && pages * page.limit < total,
        };
        if (!current.current || from || pages >= (current.current?.pages ?? 0)) put(held);
      }
      if (held) put(held);
    } catch (reason) {
      if (id === request.current) setError(reason);
    } finally {
      if (id === request.current) setLoading(false);
    }
  }, [fetchPage, put, status]);

  // 換成另一種狀態時從頭讀，不能接在上一種的後面。
  useEffect(() => () => { current.current = null; setData(null); }, [status]);
  const reload = useCallback(() => read(null, current.current?.pages ?? 1), [read]);
  useEffect(() => {
    if (!enabled) return;
    void read(current.current, current.current?.pages ?? 1);
    return () => { request.current += 1; };
  }, [enabled, read, until]);
  useEffect(() => {
    if (!enabled) { current.current = null; setData(null); return; }
    const onChange = (event: Event) => {
      if ((event as CustomEvent<{ scope?: string }>).detail?.scope?.startsWith('transactions')) void reload();
    };
    window.addEventListener(DATA_CHANGED_EVENT, onChange);
    return () => window.removeEventListener(DATA_CHANGED_EVENT, onChange);
  }, [enabled, reload]);

  const readMore = useCallback(() => read(current.current, (current.current?.pages ?? 0) + 1), [read]);
  /** 剛改好的一張先換上，不等整份重讀。狀態不同的就從這份清單拿掉。 */
  const replace = useCallback((next: InvoiceSummary) => {
    const now = current.current;
    if (!now) return;
    const old = now.invoices.find((invoice) => invoice.id === next.id);
    if (!old) return;
    const moved = old.bindingStatus !== next.bindingStatus;
    const step = moved ? (next.bindingStatus === 'linked' ? 1 : -1) : 0;
    const invoices = moved && status !== 'all' ? now.invoices.filter((invoice) => invoice.id !== next.id) : now.invoices.map((invoice) => (invoice.id === next.id ? next : invoice));
    put({ ...now, invoices, counts: { ...now.counts, linked: now.counts.linked + step, unlinked: now.counts.unlinked - step, pending: now.counts.pending + Number(isPending(next)) - Number(isPending(old)) } });
  }, [put, status]);

  return { data, error, loading, reload, readMore, replace };
}
