import { useLayoutEffect, useRef } from 'react';
import { MOTION } from '@/lib/generated/design';

/**
 * CSS 做不到、要用 element.animate() 的動作都從這裡走。能用 CSS 就用 CSS。
 * globals.css 的「減少動態效果」只管得到 CSS，管不到 element.animate()，所以都要先問 canMove()。
 */
const matches = (query: string) => window.matchMedia(query).matches;
const isCalm = () => matches('(prefers-reduced-motion: reduce)');

/** 減少動態效果、高對比，或分頁在背景時，一律直接換成最後的樣子。 */
export const canMove = () => !document.hidden && !isCalm() && !matches('(forced-colors: active)');

/** 播一次就結束的動畫，只用 opacity 與 transform。不能動時回傳 null。 */
export function play(node: Element | null | undefined, frames: Keyframe[], options: KeyframeAnimationOptions = {}) {
  if (!node || !canMove()) return null;
  return node.animate(frames, { duration: MOTION.expand, easing: MOTION.ease, ...options });
}

export const FADE_IN: Keyframe[] = [{ opacity: 0 }, { opacity: 1 }];
export const FADE_OUT: Keyframe[] = [{ opacity: 1 }, { opacity: 0 }];

/** 連按兩下的人，第二下大多在這段時間裡。 */
const SECOND_TAP_MS = 500;

/** 收起一張卡片：淡出播完才輪到畫面把它拿掉。不能動時馬上就好。 */
export async function fadeOut(node: Element | null | undefined) {
  if (node) holdPress(MOTION.exit + SECOND_TAP_MS);
  await play(node, FADE_OUT, { duration: MOTION.exit, fill: 'forwards', id: 'leave' })?.finished.catch(() => {});
}

/** 最後一次按在畫面的哪裡。 */
let pressed = { x: NaN, y: NaN };
if (typeof window !== 'undefined') window.addEventListener('pointerdown', ({ clientX: x, clientY: y }) => { pressed = { x, y }; }, { capture: true, passive: true });
/** 同一根手指連按兩下，位置會差一點。 */
const FINGER = 24;

/**
 * 卡片收起來以後，下面的內容會移上來。這段時間再按在同一個地方不算，連按兩下的第二下才不會打開剛好移上來的東西。
 * 按了別的地方就表示不是連按，之後照常。用鍵盤不受影響。
 */
function holdPress(time: number) {
  const first = pressed;
  const release = () => { window.removeEventListener('click', swallow, true); window.clearTimeout(timer); };
  const swallow = (event: MouseEvent) => {
    if (!event.detail) return;
    if (!(Math.hypot(event.clientX - first.x, event.clientY - first.y) <= FINGER)) { release(); return; }
    event.preventDefault();
    event.stopPropagation();
  };
  const timer = window.setTimeout(release, time);
  window.addEventListener('click', swallow, true);
}

/**
 * 亮一下再淡掉：剛記好的那一列、剛變動的數字。沒有位移，所以減少動態時停留一樣久，只是不淡出。
 * bleed 是底色往左右多畫多少。畫出來的不佔位置，字放大時整頁才不會變得可以左右捲。
 */
export function glow(element: Element, bleed?: string) {
  // 還亮著又變了一次，先拿掉前一次的，才讀得到原本的底色。
  for (const animation of element.getAnimations()) if (animation.id === 'glow') animation.cancel();
  const paint = (color: string) => ({ backgroundColor: color, ...(bleed && { boxShadow: `${bleed} 0 ${color}, -${bleed} 0 ${color}` }) });
  const on = paint('var(--fresh)'), off = paint(getComputedStyle(element).backgroundColor);
  element.animate(isCalm() ? [on, on] : [on, { ...on, offset: 0.5 }, off], { duration: MOTION.mark, id: 'glow' });
}

/** 選取的底從上一個選項滑到現在這個。pseudo 是畫那塊底的 ::before 或 ::after。 */
export function slideFrom(now: Element, before: { left: number; top: number; width: number }, pseudo: '::before' | '::after') {
  const box = now.getBoundingClientRect();
  if (!before.width || !box.width) return;
  const start = `translate(${before.left - box.left}px, ${before.top - box.top}px) scaleX(${before.width / box.width})`;
  play(now, [{ transform: start, transformOrigin: '0 0' }, { transform: 'none', transformOrigin: '0 0' }], { duration: MOTION.toggle, pseudoElement: pseudo, id: 'slide' });
}

/** 換月份時從時間的方向進來：往後從右邊、往前從左邊。value 要能直接比大小，例如 2026-12；還沒讀好時給空字串。 */
export function useSlide<T extends HTMLElement>(value: string) {
  const node = useRef<T>(null);
  const previous = useRef('');
  useLayoutEffect(() => {
    const from = previous.current;
    if (!value || from === value) return;
    previous.current = value;
    if (!from) return;
    const animation = play(node.current, [{ opacity: 0, transform: `translateX(${value > from ? SHIFT : -SHIFT}px)` }, { opacity: 1, transform: 'none' }], { id: 'month' });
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
      const { clientX, clientY, button, detail, ctrlKey, metaKey, shiftKey, altKey } = event;
      // 補的 click 不會移動焦點，按的是輸入框時要自己放進去。按著 ⌘ 或 Ctrl 是要開新分頁，也要一起帶上。
      target.closest<HTMLElement>('input, select, textarea, button, a[href], [tabindex]')?.focus();
      target.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, view: window, clientX, clientY, button, detail, ctrlKey, metaKey, shiftKey, altKey }));
    }, { capture: true, once: true });
  };
  window.addEventListener('pointerdown', press, true);
  return transition.finished.catch(() => {}).finally(() => window.removeEventListener('pointerdown', press, true));
}

/** 整個畫面一起換顏色時用，例如深淺色。 */
export function crossfade(update: () => void) {
  const root = document.documentElement;
  if (!document.startViewTransition || !canMove()) { update(); return; }
  // 各個元件自己的顏色轉場先關掉，不然新的畫面還會再變一次。連續換好幾次時，最後一次播完才打開。
  root.dataset.still = '';
  const mine = (latest = document.startViewTransition(update));
  void interruptible(mine).then(() => { if (latest === mine) delete root.dataset.still; });
}
let latest: ViewTransition | null = null;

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
