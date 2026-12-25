'use client';

import { useEffect, useRef } from 'react';
import { focusSearch } from './FilterBar';

type Actions = {
  /** 清單上看得到的順序。 */
  ids: string[];
  openId: string | null;
  open: (id: string) => void; close: () => void; toggle: (id: string) => void;
  /** 沒有打開的面板時，Esc 用來取消選取。 */
  clearSelection: (() => void) | null;
  help: () => void;
};

const rowOf = (id: string) => document.querySelector<HTMLElement>(`[data-tx="${CSS.escape(id)}"]`);
/** 把焦點放到清單的那一筆，並捲進畫面。找不到（已經刪除）時回到清單。 */
export function focusRow(id: string | null) {
  const row = id ? rowOf(id) : null;
  const target = row?.querySelector<HTMLElement>('[data-open-tx], button') ?? document.getElementById('transaction-list');
  target?.focus({ preventScroll: true });
  row?.scrollIntoView({ block: 'nearest' });
}

const isTyping = (target: Element | null) => !!target?.closest('input:not([type="checkbox"]), textarea, select, [contenteditable="true"]');
/** 有對話框、面板或選單打開時，按鍵歸它們。 */
const isCovered = () => !!document.querySelector('[data-slot="dialog-content"], .ui-sheet, .tx-pop, .shell-menu');

export function useListKeys(actions: Actions) {
  const latest = useRef(actions);
  useEffect(() => { latest.current = actions; });

  useEffect(() => {
    const onKeyDown = (event: KeyboardEvent) => {
      // 注音選字中的按鍵屬於輸入法；Safari 選字結束後的 Enter 只能從 keyCode 229 認出來。
      if (event.defaultPrevented || event.isComposing || event.keyCode === 229 || event.ctrlKey || event.metaKey || event.altKey) return;
      const target = event.target instanceof Element ? event.target : null;
      if (isTyping(target) || isCovered()) return;
      const { ids, openId, open, close, toggle, clearSelection, help } = latest.current;
      const panel = document.getElementById('transaction-detail');
      const inPanel = !!panel?.contains(target);
      const focused = target?.closest<HTMLElement>('[data-tx]')?.dataset.tx ?? null;

      switch (event.key) {
        case '/': event.preventDefault(); focusSearch(); return;
        case '?': event.preventDefault(); help(); return;
        case 'Escape':
          if (openId) { event.preventDefault(); close(); focusRow(openId); } else if (clearSelection) { event.preventDefault(); clearSelection(); }
          return;
        case 'ArrowDown':
        case 'ArrowUp': {
          // 焦點在面板的按鈕上時，方向鍵用來捲動面板；在面板本身或清單時才換筆。
          if (inPanel ? target !== panel : target !== document.body && !target?.closest('main')) return;
          const at = ids.indexOf(focused ?? openId ?? '');
          const next = at < 0 ? firstVisible(ids) : ids[at + (event.key === 'ArrowDown' ? 1 : -1)];
          if (!next) return;
          event.preventDefault();
          if (openId) open(next);
          if (inPanel) rowOf(next)?.scrollIntoView({ block: 'nearest' });
          else focusRow(next);
          return;
        }
        case 'x':
        case 'X': {
          const id = focused ?? openId;
          if (id && ids.includes(id)) { event.preventDefault(); toggle(id); }
          return;
        }
        case 'Enter':
          // 按鈕自己會打開面板。用鍵盤打開的人接著要看內容，焦點跟過去；上下鍵仍然可以換筆。
          if (focused && target?.closest('[data-open-tx]')) requestAnimationFrame(() => document.getElementById('transaction-detail')?.focus({ preventScroll: true }));
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, []);
}

/** 還沒有選到任何一筆時，從畫面上看得到的第一筆開始。 */
function firstVisible(ids: string[]) {
  const top = 180; // 頂欄、表頭與日期標題的高度
  return ids.find((id) => (rowOf(id)?.getBoundingClientRect().top ?? -1) >= top) ?? ids[0];
}
