// tests/e2e/support/motion.ts — 記下頁面用 element.animate() 播了哪些動畫。CSS 動畫另外看 animationstart。
import type { Page } from '@playwright/test';

export interface Played { id: string; duration: number; row: string }
type Recorder = Window & { played?: Played[] };

/** 要在 goto 之前呼叫。 */
export const recordMotion = (page: Page) => page.addInitScript(() => {
  const list: Played[] = [];
  (window as Recorder).played = list;
  const animate = Element.prototype.animate;
  Element.prototype.animate = function (frames, options) {
    const { id = '', duration = 0 } = typeof options === 'object' ? options : { duration: options };
    list.push({ id, duration: Number(duration), row: (this as HTMLElement).dataset?.move ?? '' });
    return animate.call(this, frames, options);
  };
});
export const played = (page: Page, id: string) => page.evaluate((id) => (window as Recorder).played!.filter((one) => one.id === id), id);
export const forget = (page: Page) => page.evaluate(() => { (window as Recorder).played!.length = 0; });
/** 等滑動的東西停下來。要用座標去按或拖之前呼叫，人也是看到停了才去抓。不會結束的動畫（骨架、轉圈）不等。 */
export const settled = (page: Page) => page.waitForFunction(() => !document.getAnimations().some((animation) => animation.playState === 'running' && animation.effect?.getComputedTiming().endTime !== Infinity));
