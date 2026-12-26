'use client';

import { useCallback, useEffect, useLayoutEffect, useRef, useState } from 'react';
import { apiGet, DATA_CHANGED_EVENT } from '@/lib/clientApi';
import { writeFilters, type Filters } from './filters';
import type { Tx } from './model';
import { saveList, savedList } from './urlState';

export const PAGE_SIZE = 50;
/** 伺服器一次最多給 500 筆。 */
const MAX_PAGE = 500;

export type Totals = { income: number; expense: number; net: number };
export type DayTotals = Record<string, { income: number; expense: number }>;
type Loaded = { key: string; rows: Tx[]; pages: number; total: number; totals: Totals | null; days: DayTotals;
  /** 每次重新讀取都不同，載入更多時不變。選取靠它知道要再核對。 */
  revision: number;
};

/** 一筆轉帳只列一次。匯出不加，轉出與轉入兩筆都要在檔案裡。 */
const MERGED = '&mergeTransfers=1';

async function fetchPage(key: string, page: number, limit: number, extra = ''): Promise<Omit<Loaded, 'key' | 'pages' | 'revision'>> {
  const data = await apiGet(`/api/transactions?page=${page}&limit=${limit}&includeLinkedInvoice=1${extra}${key && `&${key}`}`);
  const { days = {}, ...totals } = data.summary ?? {};
  return { rows: data.items ?? data.data ?? [], total: Number(data.total) || 0, totals: data.summary ? totals as Totals : null, days };
}

function merge(before: Tx[], after: Tx[]) {
  const known = new Set(before.map((tx) => tx.id));
  return [...before, ...after.filter((tx) => !known.has(tx.id))];
}

let revisions = 0;

/** 從頭讀 pages 頁（每頁 50 筆），超過伺服器上限時分次讀。 */
async function fetchPages(key: string, pages: number): Promise<Loaded> {
  const wanted = pages * PAGE_SIZE;
  const limit = Math.min(MAX_PAGE, wanted);
  const first = await fetchPage(key, 1, limit, `&summary=1${MERGED}`);
  const result: Loaded = { key, ...first, pages, revision: ++revisions };
  for (let page = 2; result.rows.length < Math.min(wanted, first.total) && (page - 1) * limit < wanted; page += 1) {
    const next = await fetchPage(key, page, limit, `&summary=1${MERGED}`);
    if (next.rows.length === 0) break;
    result.rows = merge(result.rows, next.rows);
    Object.assign(result.days, next.days);
  }
  result.pages = Math.max(pages, Math.ceil(result.rows.length / PAGE_SIZE)); // 一次讀 500 筆時會多讀一些
  return result;
}

/** 全部符合條件的交易。讀到一半有人記帳或刪帳，頁與頁之間會錯開而漏掉幾筆，這時 whole 是 false。 */
async function readAll(filters: Filters, extra: string): Promise<{ rows: Tx[]; whole: boolean }> {
  const key = writeFilters(filters).toString();
  const totals = new Set<number>();
  let rows: Tx[] = [];
  for (let page = 1; ; page += 1) {
    const next = await fetchPage(key, page, MAX_PAGE, extra);
    totals.add(next.total);
    rows = merge(rows, next.rows);
    if (next.rows.length === 0 || page * MAX_PAGE >= next.total) return { rows, whole: totals.size === 1 && rows.length === next.total };
  }
}

/** 「選取全部」用的，加上 MERGED，和清單上看到的筆數相同。 */
export const fetchAll = async (filters: Filters) => (await readAll(filters, MERGED)).rows;

/** 讀了三次，每次都有人在改。 */
export class StillChanging extends Error {}
/** 匯出用的，一定是完整的。轉出與轉入兩筆都在。 */
export async function fetchWhole(filters: Filters): Promise<Tx[]> {
  for (let tries = 0; tries < 3; tries += 1) {
    const { rows, whole } = await readAll(filters, '');
    if (whole) return rows;
  }
  throw new StillChanging();
}

/** 網址指定的那一筆不在清單裡時，用它的日期去找，才拿得到和清單相同的欄位。 */
export async function fetchOne(id: string): Promise<Tx | null> {
  const { date } = await apiGet(`/api/transactions/${encodeURIComponent(id)}`) as { date: string };
  const { rows } = await fetchPage(`dateFrom=${date}&dateTo=${date}`, 1, MAX_PAGE);
  return rows.find((tx) => tx.id === id) ?? null;
}

/**
 * 交易清單。更新時保留原本的內容；讀取失敗時，同一組條件的舊清單也會留著，由畫面說明不是最新的。
 * 其他地方改了交易（表單、離線補送），用 notifyDataChanged('transactions…') 通知，這裡就會重讀。
 */
export function useTransactionList(filterKey: string) {
  const [data, setData] = useState<Loaded | null>(null);
  const [error, setError] = useState<unknown>(null);
  const [loading, setLoading] = useState(true);
  const [loadingMore, setLoadingMore] = useState(false);
  const [moreFailed, setMoreFailed] = useState(false);
  const request = useRef(0);
  const current = useRef<Loaded | null>(null);
  const scrollTo = useRef(0);
  const shownBefore = useRef('');

  const show = useCallback((next: Loaded) => {
    current.current = next;
    setData(next);
    setError(null);
  }, []);

  const load = useCallback(async (pages: number) => {
    const id = ++request.current;
    setLoading(true);
    setLoadingMore(false);
    setMoreFailed(false);
    try {
      const next = await fetchPages(filterKey, pages);
      if (id !== request.current) return false;
      show(next);
      return true;
    } catch (reason) {
      if (id === request.current) setError(reason);
      return false;
    } finally {
      if (id === request.current) setLoading(false);
    }
  }, [filterKey, show]);

  const reload = useCallback(
    () => load(current.current?.key === filterKey ? current.current.pages : 1),
    [load, filterKey],
  );

  useEffect(() => {
    const saved = savedList();
    scrollTo.current = saved.scroll;
    void load(Math.min(40, Math.max(1, Math.ceil(saved.count / PAGE_SIZE))));
    return () => { request.current += 1; };
  }, [load]);

  useEffect(() => {
    const onChange = (event: Event) => {
      if ((event as CustomEvent<{ scope?: string }>).detail?.scope?.startsWith('transactions')) void reload();
    };
    window.addEventListener(DATA_CHANGED_EVENT, onChange);
    return () => window.removeEventListener(DATA_CHANGED_EVENT, onChange);
  }, [reload]);

  const loadMore = useCallback(async () => {
    const before = current.current;
    if (!before || before.key !== filterKey) return;
    const id = ++request.current;
    setLoadingMore(true);
    setMoreFailed(false);
    try {
      const next = await fetchPage(filterKey, before.pages + 1, PAGE_SIZE, `&summary=1${MERGED}`);
      if (id !== request.current) return;
      // 別的地方同時新增或刪除過，頁與頁之間會錯開，整份重讀才不會漏。
      if (next.total !== before.total) return void await load(before.pages + 1);
      show({ ...before, ...next, rows: merge(before.rows, next.rows), days: { ...before.days, ...next.days }, pages: before.pages + 1 });
    } catch {
      if (id === request.current) setMoreFailed(true);
    } finally {
      if (id === request.current) setLoadingMore(false);
    }
  }, [filterKey, load, show]);

  // 記下讀到哪裡。返回這一頁時先讀同樣的筆數，再捲回原位。
  const ready = data?.key === filterKey;
  useLayoutEffect(() => {
    if (!ready) return;
    if (scrollTo.current > 0) window.scrollTo(0, scrollTo.current);
    else if (shownBefore.current && shownBefore.current !== filterKey) window.scrollTo(0, 0); // 換了條件（例如在最下面按「看 11 月」）從頭看
    shownBefore.current = filterKey;
    scrollTo.current = 0;
  }, [ready, filterKey]);
  const count = ready ? data.pages * PAGE_SIZE : 0;
  useEffect(() => {
    if (!count) return;
    const save = () => saveList({ txCount: count, txScroll: Math.round(window.scrollY) });
    let timer = setTimeout(save, 200);
    const onScroll = () => { clearTimeout(timer); timer = setTimeout(save, 200); };
    window.addEventListener('scroll', onScroll, { passive: true });
    return () => { clearTimeout(timer); window.removeEventListener('scroll', onScroll); };
  }, [count]);

  return {
    /** 目前條件的清單。換條件時會先是上一組的內容，用 stale 分辨。 */
    data,
    stale: !!data && !ready,
    loading, loadingMore, moreFailed, error, reload, loadMore,
  };
}
