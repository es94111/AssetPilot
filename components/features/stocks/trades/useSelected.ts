'use client';

import { useCallback, useMemo, useState } from 'react';
import { fromDividend, type ListedTrade } from '../shared/records';

const NONE: ReadonlySet<string> = new Set();

/**
 * 選了哪幾筆。選取一定是目前條件看得到的：條件一換就清掉，清單重讀後不在的自動移出，
 * 所以畫面上寫的筆數、金額和真正送出的一定相同。
 */
export function useSelected(rows: readonly ListedTrade[], filterKey: string) {
  const [state, setState] = useState({ key: filterKey, ids: NONE, on: false });
  // 換了條件再換回來，也要重新選。
  if (state.key !== filterKey) setState({ key: filterKey, ids: NONE, on: false });
  const mine = state.key === filterKey ? state : { ids: NONE, on: false };
  const able = useMemo(() => rows.filter((trade) => !fromDividend(trade)), [rows]);
  const picked = useMemo(() => able.filter((trade) => mine.ids.has(trade.id)), [able, mine.ids]);
  const put = useCallback((ids: ReadonlySet<string>, on = true) => setState({ key: filterKey, ids, on }), [filterKey]);
  return {
    on: mine.on, picked, able,
    has: (id: string) => mine.ids.has(id),
    start: () => put(NONE),
    stop: () => put(NONE, false),
    toggle: (id: string) => { const next = new Set(mine.ids); if (!next.delete(id)) next.add(id); put(next); },
    all: () => put(new Set(able.map((trade) => trade.id))),
  };
}
