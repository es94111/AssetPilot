'use client';

import { useLayoutEffect, useRef, useState, type PointerEvent } from 'react';

const EDGE = 72, STEP = 12;

interface Drag { id: string; element: HTMLElement; startY: number; startTop: number; pageY: number; clientY: number }

/**
 * 直向清單的拖曳排序，滑鼠與手指都能用。拖的時候其他項目即時讓開，放手才呼叫 onDrop；按 Esc 取消。
 * 鍵盤不走這裡，頁面要另外給上移、下移的按鈕。
 */
export function useDragOrder<T extends string>(ids: readonly T[], onDrop: (id: T, to: number) => void) {
  const [order, setOrder] = useState<readonly T[] | null>(null);
  const [dragging, setDragging] = useState<T | null>(null);
  const drag = useRef<Drag | null>(null);
  const items = useRef(new Map<string, HTMLElement>());
  const live = order ?? ids;

  /** 讓拖著的那張跟著手指：transform 不影響 offsetTop，換位置後重算差多少。 */
  const follow = () => {
    const now = drag.current;
    if (!now) return;
    now.element.style.transform = `translateY(${now.startTop + now.pageY - now.startY - now.element.offsetTop}px)`;
  };
  useLayoutEffect(follow);

  const settle = () => {
    const now = drag.current;
    if (!now) return;
    const top = now.startTop + now.pageY - now.startY, bottom = top + now.element.offsetHeight;
    setOrder((old) => {
      const list = [...(old ?? ids)], from = list.indexOf(now.id as T);
      const box = (id: T | undefined) => (id ? items.current.get(id) : undefined);
      const above = box(list[from - 1]), below = box(list[from + 1]);
      let to = from;
      if (above && top < above.offsetTop + above.offsetHeight / 2) to = from - 1;
      else if (below && bottom > below.offsetTop + below.offsetHeight / 2) to = from + 1;
      if (to === from) return old;
      list.splice(from, 1);
      list.splice(to, 0, now.id as T);
      return list;
    });
    follow();
  };

  // 拖到畫面上下緣時自動捲動。
  const scrolling = useRef(0);
  const scroll = () => {
    const now = drag.current;
    if (!now) return;
    const by = now.clientY < EDGE + 40 ? -STEP : now.clientY > window.innerHeight - EDGE ? STEP : 0;
    if (by) {
      const before = window.scrollY;
      window.scrollBy(0, by);
      now.pageY += window.scrollY - before;
      settle();
    }
    scrolling.current = requestAnimationFrame(scroll);
  };

  const finish = (save: boolean) => {
    const now = drag.current;
    if (!now) return;
    cancelAnimationFrame(scrolling.current);
    now.element.style.transform = '';
    drag.current = null;
    setDragging(null);
    setOrder(null);
    if (save) onDrop(now.id as T, live.indexOf(now.id as T));
  };

  const finishRef = useRef(finish);
  useLayoutEffect(() => { finishRef.current = finish; });
  useLayoutEffect(() => {
    if (!dragging) return;
    const onKey = (event: KeyboardEvent) => { if (event.key === 'Escape') finishRef.current(false); };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [dragging]);
  useLayoutEffect(() => () => cancelAnimationFrame(scrolling.current), []);

  return {
    order: live,
    dragging,
    itemRef: (id: T) => (node: HTMLElement | null) => { if (node) items.current.set(id, node); else items.current.delete(id); },
    handle: (id: T) => ({
      onPointerDown(event: PointerEvent<HTMLElement>) {
        const element = items.current.get(id);
        if (event.button !== 0 || !element) return;
        event.preventDefault();
        event.currentTarget.setPointerCapture(event.pointerId);
        drag.current = { id, element, startY: event.pageY, startTop: element.offsetTop, pageY: event.pageY, clientY: event.clientY };
        setDragging(id);
        scrolling.current = requestAnimationFrame(scroll);
      },
      onPointerMove(event: PointerEvent<HTMLElement>) {
        if (!drag.current) return;
        drag.current.pageY = event.pageY;
        drag.current.clientY = event.clientY;
        settle();
      },
      onPointerUp: () => finish(true),
      onPointerCancel: () => finish(false),
    }),
  };
}
