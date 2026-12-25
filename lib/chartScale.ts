// 圖表共用的純計算：刻度、座標、路徑、標籤位置、排名分級、月曆格。不碰瀏覽器，直接用 node 測試。
import { addDays, weekdayOf } from './reportHeatmap';

/** 畫面上的一點，單位是 px。 */
export type Point = readonly [x: number, y: number];
/** 可能缺資料的一點。null 代表那天沒有資料，線要斷開。 */
export type Gap = Point | null;

// ── 刻度 ────────────────────────────────────────────────────────

const STEPS = [1, 2, 2.5, 5, 10];
/** 去掉 0.1 + 0.2 這種浮點尾數。 */
const clean = (value: number) => Number(value.toPrecision(12));

export interface TickOptions {
  /** 大約要幾條格線，預設 4。 */
  count?: number;
  /** 從 0 開始。長條與面積一定要開。 */
  zero?: boolean;
  /** 刻度只能是整數（台幣）。 */
  integer?: boolean;
}

/** 整齊的刻度，間距只會是 1、2、2.5、5 乘以 10 的次方。第一個和最後一個刻度一定包住全部資料。 */
export function niceTicks(low: number, high: number, { count = 4, zero = false, integer = false }: TickOptions = {}): number[] {
  let min = Math.min(low, high), max = Math.max(low, high);
  if (!Number.isFinite(min) || !Number.isFinite(max)) return [0, 1];
  if (zero) { min = Math.min(0, min); max = Math.max(0, max); }
  if (min === max) {
    // 全部都是同一個數：上下留一點空間，線才會在中間。
    const pad = Math.abs(min) * 0.05 || 1;
    if (!zero || min !== 0) min -= zero ? 0 : pad;
    max += pad;
  }
  const rough = (max - min) / Math.max(1, count);
  const power = 10 ** Math.floor(Math.log10(rough));
  let step = clean((STEPS.find((s) => s * power >= rough * 0.999) ?? 10) * power);
  if (integer && !Number.isInteger(step)) step = step < 1 ? 1 : 5 * power;
  const from = Math.floor(clean(min / step)), to = Math.ceil(clean(max / step));
  return Array.from({ length: to - from + 1 }, (_, i) => clean((from + i) * step));
}

/** 直線比例尺：把 [from, to] 對應到 [start, end]。from 等於 to 時回傳中點。 */
export function scale(from: number, to: number, start: number, end: number): (value: number) => number {
  return (value) => (to === from ? (start + end) / 2 : start + ((value - from) / (to - from)) * (end - start));
}

const dayNumber = (date: string) => Date.parse(`${date}T00:00:00Z`) / 86_400_000;
/** 兩個日期差幾天。 */
export const daysBetween = (from: string, to: string) => Math.round(dayNumber(to) - dayNumber(from));

export interface DateTick { date: string; unit: 'day' | 'month' | 'year' }

/** 橫軸的日期刻度，最多 max 個。一個月內用日，其餘對齊每月 1 日，超過三年對齊 1 月 1 日。 */
export function dateTicks(from: string, to: string, max = 5): DateTick[] {
  const span = daysBetween(from, to);
  if (span <= 0) return [{ date: from, unit: 'day' }];
  if (span <= 45) {
    const step = [1, 2, 5, 7, 10, 14, 21, 28].find((s) => Math.floor(span / s) + 1 <= max) ?? 30;
    // 從最後一天往回數，最新的日期一定有標。
    return Array.from({ length: Math.floor(span / step) + 1 }, (_, i): DateTick => ({ date: addDays(to, -i * step), unit: 'day' })).reverse();
  }
  const index = (date: string) => Number(date.slice(0, 4)) * 12 + Number(date.slice(5, 7)) - 1;
  const first = index(from) + (from.endsWith('-01') ? 0 : 1), last = index(to);
  const step = [1, 2, 3, 6, 12, 24, 36, 60, 120].find((s) => Math.floor(last / s) - Math.ceil(first / s) + 1 <= max) ?? 240;
  const ticks: DateTick[] = [];
  for (let m = Math.ceil(first / step) * step; m <= last; m += step) {
    ticks.push({ date: `${Math.floor(m / 12)}-${String((m % 12) + 1).padStart(2, '0')}-01`, unit: step >= 12 ? 'year' : 'month' });
  }
  return ticks;
}

// ── 路徑 ────────────────────────────────────────────────────────

const xy = ([x, y]: Point) => `${x.toFixed(2)} ${y.toFixed(2)}`;

/** 依缺資料的地方切成幾段。 */
export function runs(points: readonly Gap[]): Point[][] {
  const out: Point[][] = [];
  let open = false;
  for (const p of points) {
    if (!p) { open = false; continue; }
    if (!open) { out.push([]); open = true; }
    out[out.length - 1].push(p);
  }
  return out;
}

/** 直線連接，缺資料的地方斷開。前後都沒有資料的單獨一點不會有線，用 lonely() 另外畫。 */
export const linePath = (points: readonly Gap[]) =>
  runs(points).filter((run) => run.length > 1).map((run) => `M${run.map(xy).join('L')}`).join('');

/** 前後都缺資料的點，要畫成小圓點，不然會消失。 */
export const lonely = (points: readonly Gap[]) => runs(points).filter((run) => run.length === 1).map((run) => run[0]);

/** 單調三次曲線：每個點都通過，兩點之間不會超出真實數字。只用在航線，資產與股價一律用直線。 */
export function monotonePath(points: readonly Point[]): string {
  const p = points.filter((point, i) => i === 0 || point[0] > points[i - 1][0]);
  if (p.length < 2) return '';
  const slope = p.slice(1).map((next, i) => (next[1] - p[i][1]) / (next[0] - p[i][0]));
  const tangent = p.map((_, i) => {
    if (i === 0) return slope[0];
    if (i === p.length - 1) return slope[i - 1];
    return slope[i - 1] * slope[i] <= 0 ? 0 : 2 / (1 / slope[i - 1] + 1 / slope[i]);
  });
  let path = `M${xy(p[0])}`;
  for (let i = 0; i < p.length - 1; i += 1) {
    const third = (p[i + 1][0] - p[i][0]) / 3;
    path += `C${xy([p[i][0] + third, p[i][1] + tangent[i] * third])} ${xy([p[i + 1][0] - third, p[i + 1][1] - tangent[i + 1] * third])} ${xy(p[i + 1])}`;
  }
  return path;
}

/** 點太多時抽樣，每一小段保留頭、尾、最高、最低，形狀不會變。缺資料的位置也保留。 */
export function thin(points: readonly Gap[], limit = 500): Gap[] {
  if (points.length <= limit) return [...points];
  const size = Math.ceil(points.length / (limit / 4));
  const out: Gap[] = [];
  for (let start = 0; start < points.length; start += size) {
    const part = points.slice(start, start + size);
    const known = part.flatMap((p, i) => (p ? [i] : []));
    const keep = new Set([0, part.length - 1, part.indexOf(null)]);
    if (known.length) {
      keep.add(known.reduce((a, b) => (part[b]![1] < part[a]![1] ? b : a)));
      keep.add(known.reduce((a, b) => (part[b]![1] > part[a]![1] ? b : a)));
    }
    out.push(...part.filter((_, i) => keep.has(i)));
  }
  return out;
}

// ── 標籤：放得下才放 ─────────────────────────────────────────────

/** 估計文字寬度。寧可估寬一點，不同字型都不會疊在一起。 */
export function textWidth(text: string, size: number): number {
  let em = 0;
  for (const ch of text) {
    // 中日韓文字與全形符號，表情符號（前後兩半各一個碼位）也算一個字寬。
    if (/[\u2e80-\ufaff\ufe30-\uffef]/.test(ch)) em += 1;
    else if (/[.,:'|\s]/.test(ch)) em += 0.29;
    else em += 0.6;
  }
  return em * size;
}

export interface Box { x: number; y: number; w: number; h: number }

export const overlaps = (a: Box, b: Box, gap = 0) =>
  a.x < b.x + b.w + gap && b.x < a.x + a.w + gap && a.y < b.y + b.h + gap && b.y < a.y + a.h + gap;

/** 線段有沒有穿過方塊。 */
export function crosses(a: Point, b: Point, box: Box): boolean {
  let enter = 0, leave = 1;
  const edges = [[a[0] - b[0], a[0] - box.x], [b[0] - a[0], box.x + box.w - a[0]], [a[1] - b[1], a[1] - box.y], [b[1] - a[1], box.y + box.h - a[1]]];
  for (const [p, q] of edges) {
    if (p === 0) { if (q < 0) return false; continue; }
    const t = q / p;
    if (p < 0) enter = Math.max(enter, t); else leave = Math.min(leave, t);
    if (enter > leave) return false;
  }
  return true;
}

export interface Label<T = unknown> {
  id: string;
  /** 由最想放的位置排到勉強可以的位置。 */
  spots: (Box & { data?: T })[];
}

export interface LabelOptions {
  /** 標籤不能超出的範圍。 */
  bounds: Box;
  /** 不能壓到的線。 */
  lines?: readonly (readonly Point[])[];
  /** 不能壓到的區塊，例如飛機。 */
  blocks?: readonly Box[];
  gap?: number;
}

/** 依重要性由前往後放標籤。每個標籤試過所有位置都會撞到就不放，內容仍在文字說明與表格裡。 */
export function placeLabels<T>(labels: readonly Label<T>[], { bounds, lines = [], blocks = [], gap = 4 }: LabelOptions): Map<string, Box & { data?: T }> {
  const placed = new Map<string, Box & { data?: T }>();
  const inside = (b: Box) => b.x >= bounds.x - 0.5 && b.y >= bounds.y - 0.5 && b.x + b.w <= bounds.x + bounds.w + 0.5 && b.y + b.h <= bounds.y + bounds.h + 0.5;
  for (const { id, spots } of labels) {
    const spot = spots.find((box) => inside(box)
      && !blocks.some((b) => overlaps(box, b))
      && ![...placed.values()].some((b) => overlaps(box, b, gap))
      && !lines.some((line) => line.some((p, i) => i > 0 && crosses(line[i - 1], p, box))));
    if (spot) placed.set(id, spot);
  }
  return placed;
}

// ── 每日消費的深淺 ───────────────────────────────────────────────

export const HEAT_LEVELS = 5;

/**
 * 依「有花錢那幾天」的排名分成 1～5 級，0 代表沒有花錢。用排名而不是金額比例，付房租那天才不會讓其他日子都變成白色。
 * 同樣金額同一級；金額有高有低時，最高的那天一定最深。
 */
export function rankLevels(values: readonly (number | null | undefined)[]): number[] {
  const sorted = values.filter((v): v is number => typeof v === 'number' && Number.isFinite(v) && v > 0).sort((a, b) => a - b);
  const top = sorted[sorted.length - 1], flat = sorted[0] === top;
  return values.map((v) => {
    if (typeof v !== 'number' || !Number.isFinite(v) || v <= 0) return 0;
    if (v === top && !flat) return HEAT_LEVELS;
    const rank = (sorted.indexOf(v) + sorted.lastIndexOf(v) + 1) / 2;
    return Math.max(1, Math.ceil((rank / sorted.length) * HEAT_LEVELS));
  });
}

/** 0 是週日，1 是週一。 */
export type WeekStart = 0 | 1;

/** 單月月曆：前面補 null，讓 1 號落在正確的星期。 */
export function monthCells(yearMonth: string, weekStart: WeekStart = 1): (string | null)[] {
  const [year, month] = yearMonth.split('-').map(Number);
  const days = new Date(Date.UTC(year, month, 0)).getUTCDate();
  const lead = (weekdayOf(`${yearMonth}-01`) - weekStart + 7) % 7;
  return [...Array<null>(lead).fill(null), ...Array.from({ length: days }, (_, i) => `${yearMonth}-${String(i + 1).padStart(2, '0')}`)];
}

/** 整年週格：每一欄是一週，範圍外的格子是 null。 */
export function weekColumns(from: string, to: string, weekStart: WeekStart = 1): (string | null)[][] {
  const lead = (weekdayOf(from) - weekStart + 7) % 7, days = daysBetween(from, to) + 1;
  return Array.from({ length: Math.ceil((lead + days) / 7) }, (_, week) =>
    Array.from({ length: 7 }, (_, row) => {
      const at = week * 7 + row - lead;
      return at < 0 || at >= days ? null : addDays(from, at);
    }));
}

// ── 前五名＋其他 ────────────────────────────────────────────────

export interface SegmentItem {
  id: string;
  name: string;
  amount: number;
  /** 顏色跟著分類走，不跟名次走。請傳 `var(--cat3)` 這類變數。 */
  color: string;
}
export interface Segment extends SegmentItem {
  /** 占全部的比例，0～1。 */
  share: number;
  /** 併進「其他」的項目，由大到小。一般項目是空陣列。 */
  merged: SegmentItem[];
}

/**
 * 分類圖的資料：由大到小取前五名，小於 2% 的、第六名以後的，和本來就叫「其他」的（灰色）併在一起，固定排最後。
 * 只有一個要併時直接寫它的名字，比「其他 1 類」清楚。
 * 前五名撞色時，後面那個換成這張圖還沒用到的顏色。負數與 0 不畫。
 */
export function topSegments(items: readonly SegmentItem[], options: { palette: readonly string[]; otherColor: string; top?: number; least?: number }): Segment[] {
  const { palette, otherColor, top = 5, least = 0.02 } = options;
  const sorted = items.filter((item) => item.amount > 0).sort((a, b) => b.amount - a.amount);
  const total = sorted.reduce((sum, item) => sum + item.amount, 0);
  if (!total) return [];
  const named = sorted.filter((item) => item.color !== otherColor);
  let cut = Math.min(top, named.length);
  while (cut > 1 && named[cut - 1].amount / total < least) cut -= 1;
  if (sorted.length - cut === 1 && named.length > cut && cut < top) cut += 1;
  const leading = named.slice(0, cut);
  const used = new Set<string>();
  const wanted = new Set(leading.map((item) => item.color));
  const out: Segment[] = leading.map((item) => {
    const color = used.has(item.color) ? palette.find((c) => !used.has(c) && !wanted.has(c)) ?? item.color : item.color;
    used.add(color);
    return { ...item, color, share: item.amount / total, merged: [] };
  });
  const merged = sorted.filter((item) => !leading.includes(item));
  if (merged.length === 1) {
    out.push({ ...merged[0], color: otherColor, share: merged[0].amount / total, merged: [] });
  } else if (merged.length) {
    const amount = merged.reduce((sum, item) => sum + item.amount, 0);
    out.push({ id: 'other', name: '', amount, color: otherColor, share: amount / total, merged });
  }
  return out;
}
