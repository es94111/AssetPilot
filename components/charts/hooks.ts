'use client';

import { useCallback, useEffect, useLayoutEffect, useRef, useState, useSyncExternalStore, type KeyboardEvent, type PointerEvent, type RefObject } from 'react';
import { skyAt, type SkyName } from '@/lib/generated/design';
import { MOTION } from '@/lib/generated/design';
import { play } from '@/lib/motion';

/** 量容器寬度與字級倍數。zoom 是根字級 ÷ 16，系統字級 200% 時是 2。還沒量到時 width 是 0。 */
export function useBox<T extends HTMLElement>() {
  const [box, setBox] = useState({ width: 0, zoom: 1 });
  // 用回呼而不是 useEffect：資料晚到、容器後來才出現時也要量得到。
  const ref = useCallback((el: T | null) => {
    if (!el) return;
    // 1rem 寬的隱形方塊：瀏覽器字級改變時，它會跟著變，就能重新計算。
    const probe = document.createElement('i');
    probe.setAttribute('aria-hidden', 'true');
    probe.style.cssText = 'position:absolute;visibility:hidden;pointer-events:none;width:1rem;height:0';
    el.append(probe);
    const measure = () => {
      const width = Math.floor(el.clientWidth), zoom = probe.offsetWidth / 16 || 1;
      setBox((old) => (old.width === width && old.zoom === zoom ? old : { width, zoom }));
    };
    measure();
    const watch = new ResizeObserver(measure);
    watch.observe(el);
    watch.observe(probe);
    return () => { watch.disconnect(); probe.remove(); };
  }, []);
  return { ref, ...box };
}

const HOLD_MS = 2000, TAKE_OVER = 8, EDGE = 20;

export interface ScrubOptions {
  count: number;
  /** 容器內的位置（px）對應到第幾筆；null 表示那裡沒有東西。 */
  locate: (x: number, y: number) => number | null;
  /** 沒有在看任何一筆時，鍵盤從哪裡開始。 */
  rest: number;
  /** 上下鍵一次跳幾筆，月曆格用。 */
  row?: number;
  /** 第二個參數是鍵盤還是滑鼠、手指。鍵盤已經聽過數值，可以直接打開。 */
  onPick?: (index: number, by: 'key' | 'pointer') => void;
}

/**
 * 拖曳或滑過看數值。滑鼠移到哪裡看哪裡；手指水平移動超過 8px 才接管，垂直仍可捲頁，放手後留 2 秒。
 * 螢幕左緣 20px 不接管，留給 iPhone 的返回手勢。
 */
export function useScrub({ count, locate, rest, row, onPick }: ScrubOptions) {
  const [raw, setActive] = useState<number | null>(null);
  const active = raw === null || raw >= count ? null : raw;
  const touch = useRef<{ id: number; x: number; y: number; on: boolean } | null>(null);
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  useEffect(() => () => clearTimeout(timer.current), []);

  const show = useCallback((event: PointerEvent<HTMLElement>) => {
    const frame = event.currentTarget.getBoundingClientRect();
    const index = locate(event.clientX - frame.left, event.clientY - frame.top);
    clearTimeout(timer.current);
    if (index !== null) setActive(Math.max(0, Math.min(count - 1, index)));
    return index;
  }, [count, locate]);
  const release = useCallback(() => {
    clearTimeout(timer.current);
    timer.current = setTimeout(() => setActive(null), HOLD_MS);
  }, []);

  const handlers = {
    onPointerDown(event: PointerEvent<HTMLElement>) {
      if (event.pointerType !== 'mouse' && event.clientX >= EDGE) touch.current = { id: event.pointerId, x: event.clientX, y: event.clientY, on: false };
    },
    onPointerMove(event: PointerEvent<HTMLElement>) {
      if (event.pointerType === 'mouse') { show(event); return; }
      const start = touch.current;
      if (!start || start.id !== event.pointerId) return;
      if (!start.on && Math.abs(event.clientX - start.x) > TAKE_OVER) {
        start.on = true;
        event.currentTarget.setPointerCapture(event.pointerId);
      }
      if (start.on) show(event);
    },
    onPointerUp(event: PointerEvent<HTMLElement>) {
      if (event.pointerType === 'mouse') return;
      const start = touch.current;
      touch.current = null;
      // 點一下也會顯示那一筆。
      if (start && !start.on && Math.hypot(event.clientX - start.x, event.clientY - start.y) < TAKE_OVER) show(event);
      release();
    },
    onPointerCancel() { touch.current = null; release(); },
    onPointerLeave(event: PointerEvent<HTMLElement>) { if (event.pointerType === 'mouse') setActive(null); },
    onBlur() { clearTimeout(timer.current); setActive(null); },
    onClick(event: { currentTarget: HTMLElement; clientX: number; clientY: number }) {
      if (!onPick) return;
      const frame = event.currentTarget.getBoundingClientRect();
      const index = locate(event.clientX - frame.left, event.clientY - frame.top);
      if (index !== null) onPick(index, 'pointer');
    },
    onKeyDown(event: KeyboardEvent<HTMLElement>) {
      if (event.altKey || event.ctrlKey || event.metaKey) return;
      const now = active ?? rest;
      const next = {
        ArrowLeft: now - 1, ArrowRight: now + 1, Home: 0, End: count - 1,
        ArrowUp: row ? now - row : undefined, ArrowDown: row ? now + row : undefined,
      }[event.key];
      if (event.key === 'Escape' && active !== null) { setActive(null); return; }
      if (event.key === 'Enter' && onPick) { if (!event.repeat) onPick(now, 'key'); return; }
      if (next === undefined) return;
      event.preventDefault();
      clearTimeout(timer.current);
      if (next >= 0 && next < count) setActive(next);
      else if (active === null) setActive(now);
    },
  };
  return { active, handlers };
}

// ── 天空 ────────────────────────────────────────────────────────

const watchTheme = (notify: () => void) => {
  const watch = new MutationObserver(notify);
  watch.observe(document.documentElement, { attributes: true, attributeFilter: ['class'] });
  return () => watch.disconnect();
};
const isDark = () => document.documentElement.classList.contains('dark-mode');

/** 現在該用哪一種天空。hour 是帳本時區的時間（可以有小數）；深色主題固定用夜晚。 */
export function useSky(hour: number): SkyName {
  const dark = useSyncExternalStore(watchTheme, isDark, () => false);
  return dark ? 'night' : skyAt(hour);
}

/** 進場動畫只播一次。資料更新、切換表格都不會重播。ready 是圖真的畫出來了：讀取中就開始計時的話，還沒播就結束。 */
export function useEntrance(ready = true) {
  const [entering, setEntering] = useState(true);
  useEffect(() => {
    if (!entering || !ready) return;
    const timer = setTimeout(() => setEntering(false), 400);
    return () => clearTimeout(timer);
  }, [entering, ready]);
  return entering;
}

/**
 * 長條從 0 線長出來；數字更新時從原本的高度變到新的。長條加 data-bar（不重複的名稱）與 data-size（高度，往下是負的）。
 * 換月份時名稱全部不同，會重新長一次。內容沒變的重新讀取、切換表格、隱藏金額都不動。
 */
export function useBarMotion(bars: RefObject<SVGGElement | null>, zero: number, plot: unknown) {
  const last = useRef(new Map<string, number>());
  useLayoutEffect(() => {
    if (!bars.current) return;
    const before = last.current;
    last.current = new Map();
    for (const bar of bars.current.querySelectorAll<SVGElement>('[data-bar]')) {
      const id = bar.dataset.bar!, size = Number(bar.dataset.size), old = before.get(id) ?? 0;
      last.current.set(id, size);
      const transformOrigin = `0 ${zero}px`;
      if (Math.abs(size - old) >= 1) play(bar, [{ transform: `scaleY(${old / size})`, transformOrigin }, { transform: 'none', transformOrigin }], { duration: MOTION.chart, id: 'bar' });
    }
  }, [bars, zero, plot]);
}

/** 讀取很快就完成時不閃一下骨架：超過 300 毫秒才顯示。 */
export function useLate(waiting: boolean, delay = 300) {
  const [late, setLate] = useState(false);
  useEffect(() => {
    if (!waiting) return;
    const timer = setTimeout(() => setLate(true), delay);
    return () => { clearTimeout(timer); setLate(false); };
  }, [waiting, delay]);
  return waiting && late;
}
