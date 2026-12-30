import { useLayoutEffect, useRef } from 'react';
import { MOTION } from '@/lib/generated/design';

/** 減少動態效果或高對比時，一律直接換成最後的樣子。 */
export const canMove = () => !window.matchMedia('(prefers-reduced-motion: reduce), (forced-colors: active)').matches;

/** 播一次就結束的動畫，只用 opacity 與 transform。不能動時回傳 null。 */
export function play(node: Element | null | undefined, frames: Keyframe[], options: KeyframeAnimationOptions = {}) {
  if (!node || !canMove()) return null;
  return node.animate(frames, { duration: MOTION.expand, easing: MOTION.ease, ...options });
}

export const FADE_IN: Keyframe[] = [{ opacity: 0 }, { opacity: 1 }];
export const FADE_OUT: Keyframe[] = [{ opacity: 1 }, { opacity: 0 }];

/** 換月份時從時間的方向進來：往後從右邊、往前從左邊。value 要能直接比大小，例如 2026-12；還沒讀好時給空字串。 */
export function useSlide<T extends HTMLElement>(value: string) {
  const node = useRef<T>(null);
  const previous = useRef('');
  useLayoutEffect(() => {
    const from = previous.current;
    if (!value || from === value) return;
    previous.current = value;
    if (!from) return;
    const animation = play(node.current, [{ opacity: 0, transform: `translateX(${value > from ? SHIFT : -SHIFT}px)` }, { opacity: 1, transform: 'none' }], { id: 'slide' });
    return () => animation?.cancel();
  }, [value]);
  return node;
}
const SHIFT = 16;

/**
 * View Transitions 播放時，整個畫面都按不到東西。所以一按下去就結束動畫，並把這一下還給按到的東西，不能吃掉。
 * 換頁不要用：頁面會先停住，下一次也要等上一次播完。
 */
function interruptible(transition: ViewTransition) {
  const press = ({ clientX, clientY }: PointerEvent) => {
    transition.skipTransition();
    const target = document.elementFromPoint(clientX, clientY);
    // 滑鼠的 click 看的是按下當時的目標，那時還是整個畫面，所以要補一次。觸控會重新判斷，目標不會是 <html>。
    window.addEventListener('click', (event) => {
      if (event.target !== document.documentElement || !target || target !== document.elementFromPoint(event.clientX, event.clientY)) return;
      target.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, view: window, clientX: event.clientX, clientY: event.clientY }));
    }, { capture: true, once: true });
  };
  window.addEventListener('pointerdown', press, true);
  return transition.finished.catch(() => {}).finally(() => window.removeEventListener('pointerdown', press, true));
}

/** 整個畫面一起換顏色時用，例如深淺色。 */
export function crossfade(update: () => void) {
  const root = document.documentElement;
  if (!document.startViewTransition || !canMove()) { update(); return; }
  // 各個元件自己的顏色轉場先關掉，不然新的畫面還會再變一次。
  root.dataset.still = '';
  void interruptible(document.startViewTransition(update)).then(() => { delete root.dataset.still; });
}

let landed: (() => void) | null = null;
/** 外框第一次畫好時呼叫，登入的轉場才知道新畫面好了。 */
export const shellLanded = () => landed?.();

/** 登入後起飛：商標飛到側欄，整片天空收成首頁上方那一塊。 */
export function arrive(go: () => void) {
  if (!document.startViewTransition || !canMove()) { go(); return; }
  const update = () => new Promise<void>((done) => {
    // 新畫面太慢時不要讓舊畫面一直停住。
    const limit = setTimeout(done, 1000);
    landed = () => { clearTimeout(limit); landed = null; done(); };
    go();
  });
  try {
    void interruptible(document.startViewTransition({ update, types: ['arrive'] }));
  } catch {
    go(); // 認得 startViewTransition、但不認得 types 的舊版本
  }
}
