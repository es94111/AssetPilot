'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import type { Filters } from './filters';
import type { Tx } from './model';
import { reconcile } from './batch';
import { fetchAll, MERGED, type useTransactionList } from './useTransactionList';

type Selected = ReadonlyMap<string, Tx>;
type State = { key: string; selected: Selected; selecting: boolean };
const NONE: Selected = new Map();
const byId = (rows: Iterable<Tx>) => new Map([...rows].map((tx) => [tx.id, tx] as const));

/**
 * 選了哪些。記下整筆內容，才能算金額、說明哪幾筆會略過。
 *
 * 選取一定是「目前篩選條件看得到的交易」，批次刪除才不會動到畫面上沒有的：
 * - 選取和它的篩選條件記在一起，條件不同就當作沒有選。
 * - 「選取全部」讀到一半換了條件、又點了別筆或取消選取，結果就丟掉。
 * - 清單重讀後逐筆核對：已經不在的移出選取，內容改過的換成新的。onDropped 說明少了幾筆。
 */
export function useSelection(filters: Filters, filterKey: string, list: Pick<ReturnType<typeof useTransactionList>, 'data' | 'reload'>, onDropped: (count: number) => void) {
  const [state, setState] = useState<State>({ key: filterKey, selected: NONE, selecting: false });
  const { selected, selecting } = state.key === filterKey ? state : { selected: NONE, selecting: false };
  const revision = list.data?.key === filterKey ? list.data.revision : 0;
  const latest = useRef({ filterKey, revision, selected, list, onDropped });
  latest.current = { filterKey, revision, selected, list, onDropped };
  /** 使用者自己改過幾次選取，用來認出過時的「選取全部」。 */
  const edits = useRef(0);

  const change = useCallback((next: (current: Selected) => Selected) => setState((current) => {
    const mine = current.key === filterKey;
    const before = mine ? current.selected : NONE;
    const after = next(before);
    return after === before ? current : { key: filterKey, selected: after, selecting: mine && current.selecting };
  }), [filterKey]);
  const edit = useCallback((next: (current: Selected) => Selected) => { edits.current += 1; change(next); }, [change]);

  /** 手機要先按「選取」才會出現勾選。 */
  const start = useCallback(() => setState({ key: filterKey, selected: NONE, selecting: true }), [filterKey]);
  const clear = useCallback(() => { edits.current += 1; setState({ key: filterKey, selected: NONE, selecting: false }); }, [filterKey]);
  useEffect(clear, [clear]); // 換了條件再換回來，也要重新選

  const toggle = useCallback((tx: Tx) => edit((current) => {
    const next = new Map(current);
    if (!next.delete(tx.id)) next.set(tx.id, tx);
    return next;
  }), [edit]);
  /** 已經全選就取消，否則把目前看得到的都加進來。 */
  const toggleAll = useCallback((rows: readonly Tx[]) => edit((current) => (
    rows.every((tx) => current.has(tx.id)) ? NONE : new Map([...current, ...byId(rows)])
  )), [edit]);
  const drop = useCallback((ids: Iterable<string>) => change((current) => {
    const next = new Map(current);
    for (const id of ids) next.delete(id);
    return next.size === current.size ? current : next;
  }), [change]);

  /** 目前條件的全部交易。讀到一半清單更新過，手上的可能是舊的，再讀一次。 */
  const readAll = useCallback(async () => {
    for (let tries = 1; ; tries += 1) {
      const before = latest.current.revision;
      const rows = await fetchAll(filters, MERGED);
      if (tries === 3 || latest.current.revision === before) return rows;
    }
  }, [filters]);

  const selectAll = useCallback(async () => {
    const mine = edits.current;
    const current = () => edits.current === mine && latest.current.filterKey === filterKey;
    try {
      const rows = await readAll();
      if (!current()) return;
      change(() => byId(rows));
      // 有人剛記了新的，清單也要跟上，才看得到自己選了什麼。
      if (rows.length !== latest.current.list.data?.total) void latest.current.list.reload();
    } catch (error) {
      if (current()) throw error;
    }
  }, [change, filterKey, readAll]);

  useEffect(() => {
    const { selected: chosen, list: { data } } = latest.current;
    if (!revision || !data || chosen.size === 0) return;
    let active = true;
    const check = (rows: Iterable<Tx>) => {
      const found = byId(rows);
      const gone = [...latest.current.selected.keys()].filter((id) => !found.has(id)).length;
      change((current) => reconcile(current, found));
      if (gone > 0) latest.current.onDropped(gone);
    };
    const loaded = byId(data.rows);
    if (data.rows.length >= data.total || [...chosen.keys()].every((id) => loaded.has(id))) check(data.rows);
    // 選了還沒載入到的：要讀完全部才知道在不在。讀不到就先留著，送出時伺服器會再核對版本。
    else readAll().then((rows) => { if (active) check(rows); }, () => {});
    return () => { active = false; };
  }, [revision, change, readAll]);

  /** 送出前再核對一次：畫面上確認的那幾筆，就是目前條件下選取的那幾筆。 */
  const isCurrent = useCallback((rows: readonly Tx[]) => (
    latest.current.filterKey === filterKey && rows.length === latest.current.selected.size && rows.every((tx) => latest.current.selected.get(tx.id) === tx)
  ), [filterKey]);

  return { selected, selecting, start, clear, toggle, toggleAll, drop, selectAll, isCurrent };
}
