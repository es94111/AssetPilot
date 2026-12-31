/** 排版時用的零件：會動的值、量字，以及最基本的方塊、圖示和文字。 */
import type { Part, Track } from './types';

/** 舞台內容的左邊界與寬 */
export const X = 28, W = 264;

/** 依時間換值。寫的順序就是演的順序，撞在一起時後面的會等前面的做完。 */
export class Cue {
  private keys: number[][];
  private value: number[];

  // 不用「參數屬性」的寫法：產生器直接用 Node 執行 .ts，只會拿掉型別，不會轉換語法。
  constructor(value: number[]) {
    this.value = value;
    this.keys = [[0, ...value]];
  }

  /** 還沒動過才能改開頭的值，例如第一次 show 的東西一開場是看不見的。 */
  start(...value: number[]) {
    if (this.fresh) { this.value = value; this.keys = [[0, ...value]]; }
    return this;
  }

  to(at: number, ms: number, ...value: number[]) {
    const last = this.keys[this.keys.length - 1], from = Math.max(at, last[0]);
    if (value.every((v, i) => v === this.value[i])) return this;
    if (from > last[0]) this.keys.push([from, ...this.value]);
    this.keys.push([from + ms, ...value]);
    this.value = value;
    return this;
  }

  get fresh() { return this.keys.length === 1; }

  /** 從頭到尾都停在 rest 就不必寫出來。 */
  track(...rest: number[]): Track | undefined {
    if (this.fresh && this.value.every((v, i) => v === rest[i])) return undefined;
    return this.keys.flat().map((n) => Math.round(n * 100) / 100);
  }
}

/** 還沒定稿的 Part：動作先用 Cue 累積，最後才換成軌道。 */
export type Draft = Record<string, unknown> & { k: Part['k']; o?: Cue; m?: Cue; s?: Cue; p?: Cue; parts?: Draft[] };

/* ── 量字：Barlow 600 每個字的寬（千分之一 em），中文一律 1 em ── */

const DIGIT = 538;
const NARROW: Record<string, number> = {
  ' ': 200, '!': 335, '#': 677, $: 567, '%': 833, '&': 688, '(': 316, ')': 316, '*': 398, '+': 491, ',': 265, '-': 404, '.': 273,
  '/': 447, ':': 355, ';': 314, '@': 821, _: 509, '−': 491, '–': 467, '·': 226, '•': 314, '…': 831,
  A: 648, B: 622, C: 608, D: 618, E: 592, F: 563, G: 613, H: 637, I: 262, J: 581, K: 620, L: 571, M: 715,
  N: 669, O: 621, P: 595, Q: 587, R: 613, S: 591, T: 579, U: 636, V: 610, W: 878, X: 616, Y: 599, Z: 554,
  a: 522, b: 559, c: 531, d: 559, e: 541, f: 376, g: 549, h: 544, i: 255, j: 251, k: 522, l: 239, m: 829,
  n: 544, o: 556, p: 563, q: 563, r: 376, s: 493, t: 374, u: 541, v: 504, w: 761, x: 516, y: 489, z: 455,
};
export const advance = (c: string) => (c >= '0' && c <= '9' ? DIGIT : NARROW[c] ?? 1000) / 1000;
/** 整串都是 {名稱}：引導卡用，執行時才填使用者自己的金額與名稱。 */
const SLOT = /^\{(\w+)\}$/;
export const isSlot = (text: string) => SLOT.test(text);
/** 還沒填的先留 5 個字寬，放得下「−1,234,567」。 */
export const measure = (text: string, size: number) => (isSlot(text) ? 5 : [...text].reduce((sum, c) => sum + advance(c), 0)) * size;

/** 播放器畫字以前先填好。放不下時截斷，加上「…」。 */
export function fillIn(text: string, values: Record<string, string>, size: number, max = Infinity) {
  const slot = SLOT.exec(text), value = slot ? values[slot[1]] ?? '' : text;
  if (!slot || measure(value, size) <= max) return value;
  let short = [...value];
  while (short.length && measure(short.join('') + '…', size) > max) short = short.slice(0, -1);
  return short.join('') + '…';
}

/** 放不下就停下來，不會等到畫面上才發現字被切掉。 */
export function fit(what: string, width: number, room: number) {
  if (width > room + 0.5) throw new Error(`「${what}」需要 ${Math.ceil(width)}，只有 ${Math.floor(room)}`);
}

/* ── 最基本的東西 ── */

const round = (n: number) => Math.round(n * 10) / 10;

export const box = (x: number, y: number, w: number, h: number, r: number, look: { fill?: string; line?: string }): Draft => ({ k: 'box', x, y, w, h, r, ...look });
export const icon = (x: number, y: number, size: number, name: string, tone: string): Draft => ({ k: 'icon', x, y, size, name, tone });
export const group = (parts: Draft[], at: [number, number]): Draft => ({ k: 'g', parts, at });

type Align = 'middle' | 'end' | undefined;
/** cy 是這一行字的正中央，換算成基線。 */
export const text = (x: number, cy: number, t: string, size: number, bold: number, tone: string, end?: Align): Draft => (
  { k: 'text', x, y: round(cy + size * 0.36), t, size, bold, tone, ...(end && { end }) }
);

/** 讓一個東西可以淡入淡出。 */
export function seen(part: Draft, visible = 1) {
  part.o ??= new Cue([visible]);
  return part;
}

const TYPE = 90, TYPE_WIDE = 130;

/** 可以換內容的字。打字是一個字一個字出現在最後的位置，換內容是舊的淡出、新的淡入。 */
export function words(parts: Draft[], first: string, look: { x: number; cy: number; size: number; bold: number; tone: string; end?: Align; room: number }) {
  const { x, cy, size, bold, tone, end, room } = look;
  let shown: Draft[] = [];
  const put = (t: string, visible: number) => {
    fit(t, measure(t, size), room);
    const part = seen(text(x, cy, t, size, bold, tone, end), visible);
    if (isSlot(t)) part.max = Math.floor(room);
    parts.push(part);
    return part;
  };
  const clear = (t: number) => { for (const part of shown) part.o!.to(t, 120, 0); };
  if (first) shown = [put(first, 1)];
  return {
    set(t: number, value: string) {
      clear(t);
      const next = put(value, 0);
      next.m = new Cue([0, 5]).to(t + 60, 220, 0, 0);
      next.o!.to(t + 60, 180, 1);
      shown = [next];
    },
    /** 回傳打完要多久。 */
    type(t: number, value: string) {
      clear(t);
      const width = measure(value, size);
      fit(value, width, room);
      let left = end === 'end' ? x - width : end === 'middle' ? x - width / 2 : x, at = t + 80;
      shown = [...value].map((c) => {
        const part = seen(text(left, cy, c, size, bold, tone), 0);
        part.o!.to(at, 1, 1);
        parts.push(part);
        left += advance(c) * size;
        at += advance(c) === 1 ? TYPE_WIDE : TYPE;
        return part;
      });
      return at - t;
    },
  };
}
