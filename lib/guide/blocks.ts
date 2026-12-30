/**
 * 積木：每一種對應真畫面上的一種元件，外觀照 components/ui 與 mobile/lib/ui 縮小。
 * 每個函式拿到上緣 y，回傳高度、畫法，以及哪些地方可以按、打字、換內容。
 */
import { box, Cue, fit, group, icon, isSlot, measure, seen, text, W, words, X, type Draft } from './draft';
import type { Item } from './types';

/** 可以對它做動作的地方。沒有寫的動作就是不能做，排的時候會報錯。 */
export interface Spot {
  x: number; y: number; w: number; h: number; r: number;
  group: Draft;
  /** 打勾要蓋在哪裡，預設右上角 */
  badge?: [number, number];
  /** 回傳的函式在下一步開始時執行，把反白收掉 */
  tap?: (t: number) => void | ((t: number) => void);
  /** 回傳打完要多久 */
  type?: (t: number, text: string) => number;
  set?: (t: number, text: string) => void;
  /** 0～100 */
  fill?: (t: number, to: number) => void;
}
export interface Block { h: number; group: Draft; /** '' 是整個積木，其他是裡面的一格 */ spots: Record<string, Spot> }
type Make = (item: Item, y: number) => Block;

const nothing = () => {};
const soft = (tone: string) => `${tone}/14`;
const middle = (y: number, h: number): [number, number] => [X + W / 2, y + h / 2];
const optional = (value: unknown, otherwise = '') => (value as string | undefined) ?? otherwise;
/** 「soup 午餐」→ 圖示與文字。沒有圖示時整串都是文字。 */
function label(value: string): [string | null, string] {
  const match = /^([a-z][a-z0-9-]*) (.+)$/.exec(value);
  return match ? [match[1], match[2]] : [null, value];
}

/* ── 選擇 ── */

/** 二到四個互斥的選項，底色會滑過去。 */
const tabs: Make = (item, y) => {
  const names = item.tabs as string[], h = 28, w = (W - 4) / names.length, first = (item.on as number | undefined) ?? 0;
  const pill = box(X + 2 + first * w, y + 2, w, h - 4, 8, { fill: 'raised', line: 'line' });
  pill.m = new Cue([0, 0]);
  const parts = [box(X, y, W, h, 10, { fill: 'surface2' }), pill], all = group(parts, middle(y, h)), spots: Block['spots'] = {};
  let on = first;
  const faces = names.map((name, i) => {
    fit(name, measure(name, 13), w - 6);
    const cx = X + 2 + (i + 0.5) * w;
    const off = seen(text(cx, y + h / 2, name, 13, 500, 'text2', 'middle'), i === on ? 0 : 1);
    const lit = seen(text(cx, y + h / 2, name, 13, 700, 'text', 'middle'), i === on ? 1 : 0);
    parts.push(off, lit);
    return { off, lit };
  });
  names.forEach((_, i) => {
    spots[i] = { x: X + 2 + i * w, y: y + 2, w, h: h - 4, r: 8, group: all, tap(t) {
      if (i === on) return; // 本來就選著，按了也不必閃一下
      faces[on].lit.o!.to(t, 150, 0); faces[on].off.o!.to(t, 150, 1);
      on = i;
      faces[i].off.o!.to(t, 150, 0); faces[i].lit.o!.to(t, 150, 1);
      pill.m!.to(t, 220, (i - first) * w, 0);
    } };
  });
  return { h, group: all, spots };
};

/** 可以各自選取的條件、帳戶、分類。 */
const chips: Make = (item, y) => {
  const list = item.chips as string[], h = 28, parts: Draft[] = [], all = group(parts, middle(y, h)), spots: Block['spots'] = {};
  let x = X;
  list.forEach((chip, i) => {
    const [name, words] = label(chip), left = x, w = 18 + (name ? 18 : 0) + measure(words, 12.5), on = (item.on as number[] | undefined)?.includes(i) ? 1 : 0;
    const face = (tone: string, bold: number) => [
      ...(name ? [icon(left + 9, y + 7, 14, name, tone)] : []),
      text(left + (name ? 27 : 9), y + h / 2, words, 12.5, bold, tone),
    ];
    const off = seen(group([box(left, y, w, h, 9, { fill: 'surface', line: 'lineStrong' }), ...face('text2', 500)], [0, 0]), 1 - on);
    const lit = seen(group([box(left, y, w, h, 9, { fill: 'accentSoft' }), ...face('accentText', 600)], [0, 0]), on);
    const one = group([off, lit], [left + w / 2, y + h / 2]);
    parts.push(one);
    spots[i] = { x: left, y, w, h, r: 9, group: one, tap(t) { off.o!.to(t, 150, 0); lit.o!.to(t, 150, 1); } };
    x += w + 6;
  });
  const wide = x - 6 - X;
  fit(list.join('、'), wide, W);
  spots[''] = { x: X, y, w: wide, h, r: 9, group: all };
  return { h, group: all, spots };
};

const toggle: Make = (item, y) => {
  const name = item.switch as string, h = 32, on = item.on ? 1 : 0, x = X + W - 36;
  fit(name, measure(name, 13.5), W - 48);
  const lit = seen(group([box(x, y + 5, 36, 22, 11, { fill: 'accent' })], [0, 0]), on);
  const knob = (tone: string, visible: number) => {
    const part = seen(box(x + 5, y + 9, 14, 14, 7, { fill: tone }), visible);
    part.m = new Cue([on * 12, 0]);
    return part;
  };
  const dark = knob('lineStrong', 1 - on), light = knob('onAccent', on);
  const all = group([text(X, y + h / 2, name, 13.5, 500, 'text'), box(x, y + 5, 36, 22, 11, { fill: 'surface', line: 'lineStrong' }), lit, dark, light], middle(y, h));
  let state = on;
  return { h, group: all, spots: { '': { x: x - 2, y: y + 3, w: 40, h: 26, r: 13, group: all, tap(t) {
    state = 1 - state;
    for (const one of [dark, light]) one.m!.to(t, 180, state * 12, 0);
    lit.o!.to(t, 150, state); light.o!.to(t, 150, state); dark.o!.to(t, 150, 1 - state);
  } } } };
};

/** plain 是外框樣式，一個畫面最多一顆實心。 */
const button: Make = (item, y) => {
  const [name, words] = label(item.button as string), h = 30, tone = item.plain ? 'accentText' : 'onAccent', wide = measure(words, 13.5) + (name ? 20 : 0);
  fit(words, wide, W - 16);
  const all = group([
    box(X, y, W, h, 10, item.plain ? { fill: 'surface', line: 'lineStrong' } : { fill: 'accent' }),
    ...(name ? [icon(X + (W - wide) / 2, y + 7.5, 15, name, tone)] : []),
    text(X + W / 2 + (name ? 10 : 0), y + h / 2, words, 13.5, 600, tone, 'middle'),
  ], middle(y, h));
  all.s = new Cue([1, 1]);
  return { h, group: all, spots: { '': { x: X, y, w: W, h, r: 10, group: all, tap(t) { all.s!.to(t, 90, 0.97, 0.94).to(t + 90, 160, 1, 1); } } } };
};

/* ── 填寫 ── */

/** 記一筆的大金額：左邊幣別，右邊數字。 */
const amount: Make = (item, y) => {
  const h = 34, parts = [box(X, y + 4, 48, 26, 9, { line: 'lineStrong' }), text(X + 24, y + 17, item.amount as string, 12.5, 500, 'text2', 'middle')];
  const value = words(parts, optional(item.value, '0'), { x: X + W, cy: y + 17, size: 30, bold: 600, tone: 'text', end: 'end', room: W - 60 }), all = group(parts, middle(y, h));
  return { h, group: all, spots: { '': { x: X + W - 120, y, w: 120, h, r: 10, group: all, type: value.type, set: value.set } } };
};

const field: Make = (item, y) => {
  const name = item.field as string, h = 30, focus = seen(box(X, y, W, h, 9, { line: 'accent' }), 0);
  const parts: Draft[] = [box(X, y, W, h, 9, { fill: 'surface2' }), focus, text(X + 10, y + h / 2, name, 12.5, 400, 'text2')];
  const value = words(parts, optional(item.value), { x: X + W - 10, cy: y + h / 2, size: 13.5, bold: 500, tone: optional(item.valueTone, 'text'), end: 'end', room: W - 32 - measure(name, 12.5) }), all = group(parts, middle(y, h));
  return { h, group: all, spots: { '': { x: X, y, w: W, h, r: 9, group: all, set: value.set, type(t, typed) {
    focus.o!.to(t, 100, 1);
    const ms = value.type(t, typed);
    focus.o!.to(t + ms + 200, 160, 0);
    return ms;
  } } } };
};

const search: Make = (item, y) => {
  const h = 30, hint = seen(text(X + 32, y + h / 2, item.search as string, 13, 400, 'text3'), item.value ? 0 : 1);
  const parts = [box(X, y, W, h, 15, { fill: 'surface2' }), icon(X + 11, y + 8, 14, optional(item.icon, 'search'), 'text2'), hint];
  const value = words(parts, optional(item.value), { x: X + 32, cy: y + h / 2, size: 13.5, bold: 500, tone: 'text', room: W - 44 }), all = group(parts, middle(y, h));
  return { h, group: all, spots: { '': { x: X, y, w: W, h, r: 15, group: all, tap: nothing, type(t, typed) { hint.o!.to(t, 80, 0); return value.type(t, typed); } } } };
};

/* ── 清單與說明 ── */

/** 一列。有 pick 時左邊是勾選框，沒有的話是圖示。 */
const row: Make = (item, y) => {
  const h = 38, tone = optional(item.tone, 'accentText'), picks = 'pick' in item, glow = seen(box(X - 5, y, W + 10, h, 10, { fill: 'accentSoft' }), 0), parts: Draft[] = [glow];
  let left = X, tick: Draft | undefined;
  if (picks) {
    tick = seen(group([box(X, y + 10, 18, 18, 6, { fill: 'accent' }), icon(X + 3, y + 13, 12, 'check', 'onAccent')], [X + 9, y + 19]), item.pick ? 1 : 0);
    parts.push(box(X, y + 10, 18, 18, 6, { fill: 'surface', line: 'lineStrong' }), tick);
    left += 26;
  } else if (item.icon) {
    parts.push(box(X, y + 4, 30, 30, 9, { fill: soft(tone) }), icon(X + 7, y + 11, 16, item.icon as string, tone));
    left += 38;
  }
  const value = optional(item.value), room = X + W - left - measure(value, 14.5) - (value ? 8 : 0);
  const title = words(parts, item.row as string, { x: left, cy: y + (item.sub === undefined ? h / 2 : 12), size: 14, bold: 500, tone: 'text', room });
  const sub = words(parts, optional(item.sub), { x: left, cy: y + 28, size: 12, bold: 400, tone: 'text2', room });
  const money = words(parts, value, { x: X + W, cy: y + h / 2, size: 14.5, bold: 600, tone: optional(item.valueTone, value.startsWith('+') ? 'income' : 'text'), end: 'end', room: 130 });
  const all = group(parts, middle(y, h)), whole: Spot = { x: X - 5, y, w: W + 10, h, r: 10, group: all, badge: item.icon && !picks ? [X + 27, y + 31] : undefined };
  return { h, group: all, spots: {
    '': { ...whole, tap(t) {
      if (tick) { tick.o!.to(t, 120, 1); return; }
      glow.o!.to(t, 150, 1);
      return (later) => { glow.o!.to(later, 150, 0); };
    } },
    title: { ...whole, set: title.set },
    sub: { ...whole, set: sub.set },
    value: { x: X + W - 84, y: y + 6, w: 88, h: 26, r: 8, group: all, set: money.set },
  } };
};

/** 圖示加兩行字：通知條與檔案共用。 */
function captioned(y: number, h: number, frame: Draft, sign: Draft, look: { left: number; title: string; sub: string; bold: number; at: [number, number]; r: number; spill: number; x: number }): Block {
  const parts = [frame, sign], room = W - look.left - look.spill;
  const title = words(parts, look.title, { x: X + look.left, cy: y + (look.sub ? look.at[0] : h / 2), size: 13.5, bold: look.bold, tone: 'text', room });
  const sub = words(parts, look.sub, { x: X + look.left, cy: y + look.at[1], size: 12, bold: 400, tone: 'text2', room });
  const all = group(parts, middle(y, h)), whole = { x: look.x, y, w: W - 2 * (look.x - X), h, r: look.r, group: all };
  return { h, group: all, spots: { '': { ...whole, tap: nothing, set: title.set }, sub: { ...whole, set: sub.set } } };
}
const note: Make = (item, y) => {
  const tone = optional(item.tone, 'accent'), h = 44;
  return captioned(y, h, box(X - 4, y, W + 8, h, 12, { fill: `${tone}Soft` }), icon(X + 7, y + 13, 18, item.icon as string, tone === 'accent' ? 'accentText' : tone),
    { left: 34, title: item.note as string, sub: optional(item.sub), bold: 600, at: [14, 31], r: 12, spill: 4, x: X - 4 });
};
const file: Make = (item, y) => {
  const h = 40;
  return captioned(y, h, box(X, y, W, h, 10, { fill: 'surface', line: 'line' }), icon(X + 10, y + 11, 18, optional(item.icon, 'file-text'), 'accentText'),
    { left: 38, title: item.file as string, sub: item.sub as string, bold: 500, at: [13, 29], r: 10, spill: 12, x: X });
};

const line1: Make = (item, y) => {
  const [name, first] = label(item.text as string), h = 17, indent = name ? 20 : 0, parts: Draft[] = name ? [icon(X, y + 1.5, 14, name, 'accentText')] : [];
  const value = words(parts, first, { x: X + indent, cy: y + h / 2, size: 12.5, bold: 500, tone: 'text2', room: W - indent }), all = group(parts, middle(y, h));
  return { h, group: all, spots: { '': { x: X - 4, y: y - 3, w: measure(first, 12.5) + indent + 8, h: h + 6, r: 8, group: all, set: value.set } } };
};

const codes: Make = (item, y) => {
  const list = item.codes as string[], w = (W - 8) / 2, h = Math.ceil(list.length / 2) * 28 - 4;
  const all = group(list.flatMap((code, i) => {
    const x = X + (i % 2) * (w + 8), top = y + Math.floor(i / 2) * 28;
    return [box(x, top, w, 24, 7, { fill: 'surface2' }), text(x + w / 2, top + 12, code, 13, 600, 'text', 'middle')];
  }), middle(y, h));
  return { h, group: all, spots: { '': { x: X - 3, y: y - 3, w: W + 6, h: h + 6, r: 10, group: all } } };
};

/* ── 數字與圖表 ── */

/** 首頁最大的那個數字：左邊是名稱，右邊是金額，兩個都可以換。 */
const stat: Make = (item, y) => {
  const h = 38, parts: Draft[] = [];
  const name = words(parts, item.stat as string, { x: X, cy: y + h / 2, size: 14, bold: 700, tone: 'text2', room: 130 });
  const money = words(parts, item.value as string, { x: X + W, cy: y + h / 2, size: 28, bold: 600, tone: 'text', end: 'end', room: 150 });
  const all = group(parts, middle(y, h)), whole: Spot = { x: X - 5, y, w: W + 10, h, r: 10, group: all, badge: [X + W + 1, y + 3] };
  return { h, group: all, spots: { '': { ...whole, set: money.set }, value: { ...whole, x: X + W - 130, w: 135, set: money.set }, name: { ...whole, w: 130, set: name.set } } };
};

const bar: Make = (item, y) => {
  const h = 34, value = optional(item.value), full = box(X, y + 22, W, 8, 4, { fill: optional(item.tone, 'text') });
  full.at = [X, y + 26];
  full.s = new Cue([((item.fill as number | undefined) ?? 0) / 100, 1]);
  const parts = [box(X, y + 22, W, 8, 4, { fill: 'surface2' }), full];
  const name = words(parts, item.bar as string, { x: X, cy: y + 9, size: 13, bold: 500, tone: 'text', room: W - measure(value, 13) - 8 });
  const money = words(parts, value, { x: X + W, cy: y + 9, size: 13, bold: 600, tone: 'text', end: 'end', room: 150 });
  const all = group(parts, middle(y, h)), whole = { x: X - 4, y: y - 3, w: W + 8, h: h + 4, r: 9, group: all };
  return { h, group: all, spots: { '': { ...whole, tap: nothing, set: name.set, fill(t, to) { full.s!.to(t, 420, to / 100, 1); } }, value: { ...whole, set: money.set } } };
};

const bars: Make = (item, y) => {
  const list = item.bars as [string, number][], tone = optional(item.tone, 'expenseChart'), h = 74, w = W / list.length, wide = Math.min(20, w * 0.6);
  const parts: Draft[] = [box(X, y + 57, W, 1, 0, { fill: 'line' })], all = group(parts, middle(y, h)), spots: Block['spots'] = {};
  list.forEach(([name, size], i) => {
    const cx = X + (i + 0.5) * w, tall = Math.max(2, size * 0.52), column = (fill: string) => box(cx - wide / 2, y + 57 - tall, wide, tall, 3, { fill }), lit = seen(column(tone), 0);
    parts.push(column(`${tone}/40`), lit, text(cx, y + 67, name, 12, 500, 'text2', 'middle'));
    spots[i] = { x: cx - w / 2 + 1, y: y + 57 - tall - 4, w: w - 2, h: tall + 21, r: 7, group: all, tap(t) { lit.o!.to(t, 180, 1); } };
  });
  spots[''] = { x: X, y, w: W, h, r: 9, group: all };
  return { h, group: all, spots };
};

/** 月曆：heat 是顏色深淺（0～100），marks 是有事情的日子。first 是 1 日在星期幾，日是 0。 */
const month: Make = (item, y) => {
  const { first, days } = item.month as { first: number; days: number }, heat = (item.heat as Record<string, number> | undefined) ?? {}, marks = (item.marks as number[] | undefined) ?? [];
  const w = W / 7, cell = 16, h = 14 + Math.ceil((first + days) / 7) * cell, parts: Draft[] = [], all = group(parts, middle(y, h)), spots: Block['spots'] = {};
  [...'日一二三四五六'].forEach((day, i) => parts.push(text(X + (i + 0.5) * w, y + 6, day, 12, 400, 'text3', 'middle')));
  for (let day = 1; day <= days; day += 1) {
    const at = first + day - 1, cx = X + ((at % 7) + 0.5) * w, cy = y + 14 + (Math.floor(at / 7) + 0.5) * cell;
    const lit = seen(group([box(cx - 13, cy - 8, 26, 16, 6, { fill: 'accent' }), text(cx, cy, String(day), 12, 700, 'onAccent', 'middle')], [cx, cy]), 0);
    if (heat[day]) parts.push(box(cx - 13, cy - 7, 26, 14, 5, { fill: `expenseChart/${heat[day]}` }));
    parts.push(text(cx, cy, String(day), 12, 500, 'text', 'middle'));
    if (marks.includes(day)) parts.push(box(cx + 9, cy - 6, 4, 4, 2, { fill: 'accent' }));
    parts.push(lit);
    spots[day] = { x: cx - 13, y: cy - 8, w: 26, h: 16, r: 6, group: all, tap(t) { lit.o!.to(t, 150, 1); } };
  }
  spots[''] = { x: X, y, w: W, h, r: 9, group: all };
  return { h, group: all, spots };
};

/** 走勢：實線用 fill 畫出來，base 是點線的參考線。數字 0～100，越大越高。 */
const line: Make = (item, y) => {
  const h = 70, round = (n: number) => Math.round(n * 10) / 10;
  const draw = (values: number[], tone: string, width: number, share: number, dots?: boolean): Draft => ({
    k: 'path', pts: values.flatMap((v, i) => [round(X + 4 + (i / (values.length - 1)) * (W - 8)), round(y + h - 6 - v * 0.58)]), tone, width, ...(dots && { dots }), p: new Cue([share]),
  });
  const main = draw(item.line as number[], 'text', 2.2, 0), base = item.base as number[] | undefined;
  const all = group([box(X, y + h - 1, W, 1, 0, { fill: 'line' }), ...(base ? [draw(base, 'text2', 1.8, 1, true)] : []), main], middle(y, h));
  return { h, group: all, spots: { '': { x: X, y, w: W, h, r: 9, group: all, fill(t, to) { main.p!.to(t, 900, to / 100); } } } };
};

/* ── 人與位置 ── */

const face = (x: number, y: number, name: string, tone: string) => {
  const one = group([box(x, y, 30, 30, 15, { fill: soft(tone) }), text(x + 15, y + 15, isSlot(name) ? name : [...name][0], 13.5, 700, tone, 'middle')], [x + 15, y + 15]);
  one.s = new Cue([1, 1]);
  return seen(one);
};

/** 左上角的帳本名稱，右邊是這本帳有誰。 */
const book: Make = (item, y) => {
  const h = 38, parts: Draft[] = [box(X, y + 3, 132, 32, 10, { fill: 'surface2' }), icon(X + 10, y + 11.5, 15, 'book-open', 'accentText'), icon(X + 110, y + 12, 14, 'chevron-down', 'text2')];
  const name = words(parts, item.book as string, { x: X + 32, cy: y + h / 2, size: 14, bold: 700, tone: 'text', room: 76 }), all = group(parts, middle(y, h));
  const spots: Block['spots'] = { '': { x: X, y: y + 3, w: 132, h: 32, r: 10, group: all, tap: nothing, set: name.set } };
  (item.people as string[]).forEach((who, i, list) => {
    const x = X + W - (list.length - i) * 36 + 6, one = face(x, y + 4, who, who === '你' ? 'cat9' : ['cat4', 'cat3', 'cat2'][i % 3]);
    parts.push(one);
    spots[i] = { x: x - 2, y: y + 2, w: 34, h: 34, r: 17, group: one };
  });
  return { h, group: all, spots };
};

/** 手機底部的導覽。「+」是中間的記一筆。 */
const nav: Make = (item, y) => {
  const list = item.nav as string[], h = 40, w = W / list.length, parts: Draft[] = [box(X - 12, y - 4, W + 24, 1, 0, { fill: 'line' })], all = group(parts, middle(y, h)), spots: Block['spots'] = {};
  list.forEach((entry, i) => {
    const cx = X + (i + 0.5) * w;
    if (entry === '+') {
      parts.push(box(cx - 16, y + 3, 32, 32, 16, { fill: 'accent' }), icon(cx - 9, y + 10, 18, 'plus', 'onAccent'));
      spots[i] = { x: cx - 16, y: y + 3, w: 32, h: 32, r: 16, group: all, tap: nothing };
      return;
    }
    const draw = (value: string, tone: string, visible: number) => {
      const [name, words] = label(value);
      return seen(group([icon(cx - 9, y + 3, 18, name!, tone), text(cx, y + 31, words, 12, 500, tone, 'middle')], [cx, y + 20]), visible);
    };
    const on = item.on === i ? 1 : 0;
    let off = draw(entry, 'text2', 1 - on);
    const lit = draw(entry, 'accentText', on);
    parts.push(off, lit);
    spots[i] = { x: cx - w / 2 + 2, y, w: w - 4, h, r: 10, group: all,
      tap(t) { off.o!.to(t, 150, 0); lit.o!.to(t, 150, 1); },
      set(t, value) {
        for (const old of [off, lit]) old.o!.to(t, 140, 0);
        const next = draw(value, 'accentText', 0);
        next.o!.to(t + 100, 200, 1);
        next.s = new Cue([0.7, 0.7]).to(t + 100, 260, 1, 1);
        parts.push(next);
        off = next;
      } };
  });
  return { h, group: all, spots };
};

/** 手機主畫面的 App 圖示，最多四個。plane 是我們自己。 */
const tiles: Make = (item, y) => {
  const h = 58, w = W / 4, parts: Draft[] = [], all = group(parts, middle(y, h)), spots: Block['spots'] = {};
  (item.tiles as string[]).forEach((entry, i) => {
    const [name, words] = label(entry), cx = X + (i + 0.5) * w, ours = name === 'plane';
    fit(words, measure(words, 12), w);
    const one = group([
      box(cx - 19, y, 38, 38, 10, { fill: ours ? 'accentSoft' : 'surface2' }),
      icon(cx - 10, y + 9, 20, name!, ours ? 'accentText' : 'text2'),
      text(cx, y + 50, words, 12, 500, 'text', 'middle'),
    ], [cx, y + 19]);
    one.s = new Cue([1, 1]);
    parts.push(one);
    spots[i] = { x: cx - 21, y: y - 2, w: 42, h: 42, r: 12, group: one, tap: nothing };
  });
  return { h, group: all, spots };
};

/** 欄位名稱就是積木的種類，例如 { "row": "午餐", … }。 */
const blocks: Record<string, Make> = { tabs, amount, stat, book, chips, row, field, switch: toggle, button, bar, bars, month, line, note, file, codes, search, text: line1, nav, tiles };

export function blockOf(item: Item): Make {
  const kind = Object.keys(blocks).find((name) => name in item);
  if (!kind) throw new Error(`看不懂的積木 ${JSON.stringify(item)}`);
  return blocks[kind];
}
