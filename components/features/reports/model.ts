import { addCalendarDays, endOfMonth, isCalendarIsoDate, startOfMonth } from '@/lib/calendarDates';
import { daysBetween } from '@/lib/chartScale';
import type { DashboardCategoryNode, ReportRateInfo } from '@/types/api';

/** 報表的計算：期間、和哪一段比、分類彙整。不碰瀏覽器，直接用 node 測試。 */

export type Kind = 'expense' | 'income';
export interface Range { from: string; to: string }

export const PERIODS = ['thisMonth', 'lastMonth', 'last3', 'last6', 'thisYear', 'custom'] as const;
export type Period = (typeof PERIODS)[number];
export const isPeriod = (value: unknown): value is Period => PERIODS.includes(value as Period);

/** GET /api/reports?compare=1 的比較期。哪一段由伺服器決定，畫面照回傳的日期寫。 */
export interface Comparison {
  from: string;
  to: string;
  /** 本期實際比到哪一天。 */
  through: string;
  total: number;
  /** 和本期的 categoryBreakdown 是同一種內容。直接記在父分類的 categoryId 是 null，要看 parentId。 */
  categories: DashboardCategoryNode[];
}
export interface ReportData {
  categoryBreakdown: DashboardCategoryNode[];
  dailyMap: Record<string, number>;
  monthlyMap: Record<string, number>;
  total: number;
  currency?: ReportRateInfo;
  availableCurrencies?: string[];
  /** 帶 compare=1 才有。null：比較期沒有紀錄。 */
  comparison?: Comparison | null;
}

// ── 期間 ────────────────────────────────────────────────────────

/**
 * 一個選項代表哪幾天。today 是帳本時區的今天。
 * 還沒過完的期間也算到期末：先記好的房租、保費和首頁一樣算進去，同一句「12 月花了」才會是同一個數字。
 * 平均每天和比較另外只算到今天，見 dailyAverage 與伺服器回傳的 through。
 */
export function periodRange(period: Period, today: string, from = '', to = ''): Range {
  switch (period) {
    case 'lastMonth': return { from: startOfMonth(today, -1), to: endOfMonth(today, -1) };
    case 'last3': return { from: startOfMonth(today, -2), to: endOfMonth(today) };
    case 'last6': return { from: startOfMonth(today, -5), to: endOfMonth(today) };
    case 'thisYear': return { from: `${today.slice(0, 4)}-01-01`, to: `${today.slice(0, 4)}-12-31` };
    case 'custom': {
      const start = isCalendarIsoDate(from) ? from : startOfMonth(today), end = isCalendarIsoDate(to) ? to : endOfMonth(today);
      return start <= end ? { from: start, to: end } : { from: end, to: start };
    }
    default: return { from: startOfMonth(today), to: endOfMonth(today) };
  }
}

const monthIndex = (date: string) => Number(date.slice(0, 4)) * 12 + Number(date.slice(5, 7)) - 1;
/** 從 1 日開始，到某個月的最後一天（或今天）為止，是幾個月。不是整月就回傳 0。 */
function wholeMonths({ from, to }: Range, today: string): number {
  return from.endsWith('-01') && (to === endOfMonth(to) || to === today) ? monthIndex(to) - monthIndex(from) + 1 : 0;
}

export interface Step extends Range { period: Period }

/** 往前或往後看同樣長的一段：整月移動月數，今年移動一年，其他移動天數。還沒到的期間回傳 null。 */
export function stepRange(period: Period, range: Range, today: string, direction: -1 | 1): Step | null {
  const year = range.from.slice(0, 4);
  const months = period === 'thisYear' || (range.from === `${year}-01-01` && range.to === `${year}-12-31`) ? 12 : wholeMonths(range, today);
  const days = daysBetween(range.from, range.to) + 1;
  const from = months ? startOfMonth(range.from, months * direction) : addCalendarDays(range.from, days * direction);
  const to = from && (months ? endOfMonth(from, months - 1) : addCalendarDays(from, days - 1));
  if (!from || !to || from > today) return null;
  // 剛好是常用的期間就用它的名字，網址才會跟著日子往前走。
  const preset = PERIODS.find((id) => {
    const known = id === 'custom' ? null : periodRange(id, today);
    return known?.from === from && known.to === to;
  });
  return preset ? { period: preset, ...periodRange(preset, today) } : { period: 'custom', from, to };
}

export const monthsIn = ({ from, to }: Range) => monthIndex(to) - monthIndex(from) + 1;

/** 期間的說法，對應譯文 ui.reports.when.*。 */
export function describeRange(period: Period, { from, to }: Range, today: string): { id: string; vars?: Record<string, number> } {
  if (period === 'last3' || period === 'last6' || period === 'thisYear') return { id: period };
  const [year, month] = from.split('-').map(Number), thisYear = from.slice(0, 4) === today.slice(0, 4);
  if (from === to) return thisYear ? { id: 'day', vars: { month, day: Number(from.slice(8)) } } : { id: 'dayOfYear', vars: { year, month, day: Number(from.slice(8)) } };
  if (monthsIn({ from, to }) === 1 && wholeMonths({ from, to }, today)) return thisYear ? { id: 'month', vars: { month } } : { id: 'monthOfYear', vars: { year, month } };
  if (from === `${year}-01-01` && to === `${year}-12-31`) return { id: 'year', vars: { year } };
  return { id: 'range' };
}

/** 比較的是哪一段，對應譯文 ui.reports.than.*。依伺服器回傳的日期決定，不自己猜。 */
export function describeComparison(range: Range, { from, to, through }: Pick<Comparison, 'from' | 'to' | 'through'>, today: string): { id: string; vars?: Record<string, number> } {
  const full = from.endsWith('-01') && to === endOfMonth(to);
  const year = Number(from.slice(0, 4)), month = Number(from.slice(5, 7));
  if (range.from.endsWith('-01-01') && from === `${Number(range.from.slice(0, 4)) - 1}-01-01` && monthsIn({ from: range.from, to: through }) > 1) {
    const now = range.from.slice(0, 4) === today.slice(0, 4);
    return to.endsWith('-12-31') ? { id: 'year', vars: { year } } : now ? { id: 'lastYearSame' } : { id: 'yearSame', vars: { year } };
  }
  if (range.from.endsWith('-01') && from === startOfMonth(range.from, -1) && monthsIn({ from: range.from, to: through }) === 1) {
    const now = range.from.slice(0, 7) === today.slice(0, 7), same = !(full && through === endOfMonth(through));
    return now ? { id: same ? 'lastMonthSame' : 'lastMonth' } : { id: same ? 'monthSame' : 'month', vars: { month } };
  }
  const span = monthsIn({ from: range.from, to: through });
  if (range.from.endsWith('-01') && from === startOfMonth(range.from, -span) && !(full && through === endOfMonth(through))) return { id: 'monthsSame', vars: { count: span } };
  if (full && through === endOfMonth(through)) return { id: 'months', vars: { count: monthsIn({ from, to }) } };
  return { id: 'days', vars: { count: daysBetween(from, to) + 1 } };
}

// ── 每日、每月 ──────────────────────────────────────────────────

const clean = (value: number) => Number(value.toFixed(6));
export const sum = (values: readonly number[]) => clean(values.reduce((total, value) => total + value, 0));
const sumBetween = (map: Record<string, number>, from: string, to: string) => sum(Object.entries(map).flatMap(([date, amount]) => (date >= from && date <= to ? [Number(amount) || 0] : [])));

export interface Points { ids: string[]; values: (number | null)[] }

/** 每一天的金額。還沒到又沒有紀錄的日子是 null，不是 0。「今年」只畫到這個月底，再晚有先記好的就畫到那個月底。 */
export function dailyPoints(map: Record<string, number>, { from, to }: Range, today: string): Points {
  const end = endOfMonth(Object.keys(map).reduce((latest, date) => (date > latest ? date : latest), today));
  const last = from <= today && to > end ? end : to;
  const ids = Array.from({ length: daysBetween(from, last) + 1 }, (_, i) => addCalendarDays(from, i)!);
  return { ids, values: ids.map((date) => map[date] ?? (date > today ? null : 0)) };
}
export function monthlyPoints(map: Record<string, number>, range: Range, today: string): Points {
  const ids = Array.from({ length: monthsIn(range) }, (_, i) => startOfMonth(range.from, i).slice(0, 7));
  return { ids, values: ids.map((month) => map[month] ?? (month > today.slice(0, 7) ? null : 0)) };
}
/** 沒有指定時：看兩個月以上用每月，否則用每日。年初的「今年」只過了幾天，看每日。 */
export function defaultGrain({ from, to }: Range, today: string): 'day' | 'month' {
  const until = from <= today && to > endOfMonth(today) ? endOfMonth(today) : to;
  return monthsIn({ from, to: until }) > 1 && daysBetween(from, until) > 62 ? 'month' : 'day';
}

export function biggest({ ids, values }: Points): { id: string; amount: number } | null {
  let best: { id: string; amount: number } | null = null;
  ids.forEach((id, i) => { const amount = values[i]; if (amount && amount > (best?.amount ?? 0)) best = { id, amount }; });
  return best;
}

/** 平均每天：只算已經過去的日子，今天以後先記的不算。 */
export function dailyAverage(data: ReportData, { from, to }: Range, today: string): number | null {
  const until = to > today ? today : to;
  return until < from ? null : sumBetween(data.dailyMap, from, until) / (daysBetween(from, until) + 1);
}
export const recordedDays = (data: ReportData) => Object.keys(data.dailyMap).length;

// ── 分類 ────────────────────────────────────────────────────────

export const UNCATEGORIZED = '__uncategorized__';
export interface Child { id: string | null; name: string; total: number; /** 直接記在父分類的。 */ direct: boolean }
export interface Group { id: string; name: string; color: string; total: number; children: Child[] }

/** 子分類併成父分類，由大到小。 */
export function groupCategories(nodes: readonly DashboardCategoryNode[]): Group[] {
  const groups = new Map<string, Group>();
  for (const node of nodes) {
    const total = Number(node.total);
    if (!(total > 0)) continue;
    let group = groups.get(node.parentId);
    if (!group) groups.set(node.parentId, group = { id: node.parentId, name: node.parentName || node.name, color: node.parentColor || node.color, total: 0, children: [] });
    group.total = clean(group.total + total);
    group.children.push({ id: node.categoryId, name: node.name, total, direct: node.isOtherGroup });
  }
  for (const group of groups.values()) group.children.sort((a, b) => b.total - a.total);
  return [...groups.values()].sort((a, b) => b.total - a.total);
}

export interface Move { id: string; name: string; before: number; after: number; change: number; /** 裡面同方向變化最大的子分類，沒有就是空字串。 */ child: string }

/** 這一組裡，往 change 的方向變化最大的子分類。 */
function childOf(now: Group | undefined, was: Group | undefined, change: number): string {
  const moved = new Map<string, number>();
  for (const [group, sign] of [[now, 1], [was, -1]] as const) for (const { name, total, direct } of group?.children ?? []) if (!direct) moved.set(name, (moved.get(name) ?? 0) + sign * total);
  const [top] = [...moved].filter(([, by]) => by * change > 0).sort((a, b) => Math.abs(b[1]) - Math.abs(a[1]));
  return top?.[0] ?? '';
}

/** 每個父分類的增減，變化最大的在前面。只有其中一段有的分類也算。 */
export function categoryMoves(now: readonly DashboardCategoryNode[], comparison: Comparison): Move[] {
  const after = new Map(groupCategories(now).map((group) => [group.id, group])), before = new Map(groupCategories(comparison.categories).map((group) => [group.id, group]));
  return [...new Set([...after.keys(), ...before.keys()])].map((id) => {
    const was = before.get(id)?.total ?? 0, is = after.get(id)?.total ?? 0, change = clean(is - was);
    return { id, name: (after.get(id) ?? before.get(id))!.name, before: was, after: is, change, child: childOf(after.get(id), before.get(id), change) };
  }).sort((a, b) => Math.abs(b.change) - Math.abs(a.change));
}

/** 本期比到 through 為止的合計。之後先記好的收支不算，才是同樣長的一段。 */
export const comparableTotal = (data: ReportData, range: Range, through: string) => (through >= range.to ? Number(data.total) : sumBetween(data.dailyMap, range.from, through));
/** 本期裡 through 以後有沒有先記好的收支。有的話分類要另外讀一次才能比。 */
export const recordedAfter = (data: ReportData, range: Range, through: string) => through < range.to && Object.keys(data.dailyMap).some((date) => date > through);

const VAGUE = '其他';
/** 名稱是不是只有「其他」，看不出是什麼。 */
export const isVague = (name: string) => name === VAGUE;

/**
 * 「其他」裡面有什麼，最多三個，金額大的在前面。裡面還有一個「其他」時，改寫它的子分類。
 * 結論講到的那一項（first）一定排第一個，才找得到。
 */
export function insideOf(groups: readonly Group[], first: string | null = null): string[] {
  const all = groups.flatMap<Pick<Child, 'name' | 'total'>>((group) => (isVague(group.name) ? group.children.filter((child) => !child.direct && !isVague(child.name)) : [group]));
  const names = [...new Set([...all].sort((a, b) => b.total - a.total).map(({ name }) => name))].filter(Boolean);
  return (first && names.includes(first) ? [first, ...names.filter((name) => name !== first)] : names).slice(0, 3);
}

/** 主要是哪一類造成的：和總額同方向、變化最大，而且至少占三成。回傳名稱，未分類是空字串，說不準時是 null。 */
export function mainReason(change: number, moves: readonly Move[]): string | null {
  const top = moves.find((move) => move.change * change > 0);
  if (!top || Math.abs(top.change) < Math.abs(change) * 0.3) return null;
  if (top.name !== VAGUE) return top.name;
  // 「主要是其他」等於沒說，改說裡面的那一項。還是不清楚就不說，不能換成變化比較小的那一類。
  return top.child && top.child !== VAGUE ? top.child : null;
}
