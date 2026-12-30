'use client';

import { useEffect, useLayoutEffect, useRef } from 'react';
import { FADE_IN, FADE_OUT, play } from '@/lib/motion';

/**
 * 換頁的動態。頁名、側欄和底部導覽馬上換，只有內容淡入，所以連續點也不必等。
 *
 * 不用 View Transitions：它播放時會擋住點擊（連點會漏掉），下一次換頁要等上一次播完，
 * 而且按上一頁不會播。
 */
type Source = 'pointer' | 'key' | 'history' | 'swipe';
let source: Source = 'pointer';
/** 按下去時捲到哪裡，天空的複本才會留在原位。 */
let scrolled = 0;
/** 上一次畫出來的天空。 */
let backdrop: HTMLElement | null = null;
/** 從第二格開始播，換過去的第一格才不會是空白。 */
const FRAME = 16;
export const rememberBackdrop = (node: HTMLElement | null) => { if (node) backdrop = node; };

/** 用鍵盤換頁的人一天會按很多次，不播動畫。iPhone 從邊緣滑回來時，系統已經播過了。 */
export const movesByHand = () => source === 'pointer' || source === 'history';

function useNavigationSource() {
  useEffect(() => {
    const from = (next: Source) => { source = next; scrolled = window.scrollY; };
    const onPointer = () => from('pointer'), onKey = () => from('key');
    const onHistory = (event: PopStateEvent) => from(event.hasUAVisualTransition ? 'swipe' : 'history');
    window.addEventListener('pointerdown', onPointer, true);
    window.addEventListener('keydown', onKey, true);
    // capture：要比 Next.js 的 popstate 早，它會當場把畫面換掉。
    window.addEventListener('popstate', onHistory, true);
    return () => {
      window.removeEventListener('pointerdown', onPointer, true);
      window.removeEventListener('keydown', onKey, true);
      window.removeEventListener('popstate', onHistory, true);
    };
  }, []);
}

export function useRouteMotion(pathname: string) {
  const main = useRef<HTMLElement>(null);
  const previous = useRef(pathname);
  useNavigationSource();

  useLayoutEffect(() => {
    if (previous.current === pathname) return;
    previous.current = pathname;
    // 離開首頁時留下的天空只給這一次用。這次不播也要清掉，不然會蓋到之後才打開的頁面上。
    const sky = backdrop?.isConnected ? null : backdrop;
    if (sky) backdrop = null;
    const column = main.current?.closest<HTMLElement>('.shell-col');
    if (!main.current || !column || !movesByHand()) return;

    const running = [...main.current.querySelectorAll('[data-page-head] ~ *')].map(node => play(node, FADE_IN, { id: 'shell-route', delay: -FRAME }));
    running.push(play(main.current.querySelector('.page-backdrop'), FADE_IN, { id: 'shell-sky', delay: -FRAME }));

    // 離開首頁：React 已經把天空拿掉，放回來淡出，才不會從深色一瞬間變成淺色。
    if (sky) {
      sky.dataset.sky = column.dataset.sky;
      sky.style.top = `${-scrolled}px`;
      column.append(sky);
      const leaving = play(sky, FADE_OUT, { id: 'shell-sky', fill: 'forwards' });
      if (leaving) leaving.finished.catch(() => {}).finally(() => sky.remove());
      else sky.remove();
    }
    return () => running.forEach(animation => animation?.cancel());
  }, [pathname]);

  return main;
}
