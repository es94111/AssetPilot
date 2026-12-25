import { formatMoney, formatShort, MASK } from '@/components/charts/format';
import { endOfMonth, startOfMonth, startOfWeek, type CalendarRange, type CalendarView } from '@/lib/calendarDates';
import { rankLevels, textWidth } from '@/lib/chartScale';
import type { CalendarEvent } from '@/types/api';

/** 行事曆的計算：每天有什麼、這段期間花了多少、接下來還有多少。不碰瀏覽器，直接用 node 測試。 */

export interface DayTotal { income: number; expense: number }
export interface CalendarPayload {
  anchor: string;
  view: CalendarView;
  range: CalendarRange;
  timezone: string;
  today: string;
  events: CalendarEvent[];
  /** 台幣，只算計入統計的收支。 */
  dailyTotals: Record<string, DayTotal>;
}

export interface Day {
  date: string;
  expense: number;
  income: number;
  /** 0 沒花錢，1～5 依這段期間裡有花錢的日子排名。 */
  level: number;
  events: CalendarEvent[];
  /** 還沒入帳的固定收支。 */
  planned: CalendarEvent[];
  dividends: CalendarEvent[];
}

const ORDER = { transaction: 0, dividend: 1, recurring: 2 } as const;

/** 月曆固定是六週，整週都是別的月份的就不畫。 */
export const weeksWith = (dates: readonly string[], inside: (date: string) => boolean) => dates.filter((_, i) => dates.slice(i - (i % 7), i - (i % 7) + 7).some(inside));

/** 每一天的內容。inside 是要算深淺的日子：看月份時不算前後月份補上的那幾天。 */
export function buildDays(dates: readonly string[], payload: CalendarPayload | null, inside: (date: string) => boolean): Day[] {
  const events = new Map<string, CalendarEvent[]>();
  for (const event of payload?.events ?? []) events.set(event.date, [...(events.get(event.date) ?? []), event]);
  const totals = payload?.dailyTotals ?? {};
  const levels = rankLevels(dates.map((date) => (inside(date) ? totals[date]?.expense : 0)));
  return dates.map((date, i) => {
    const list = (events.get(date) ?? []).sort((a, b) => ORDER[a.kind] - ORDER[b.kind]);
    return {
      date, level: levels[i], events: list, expense: Number(totals[date]?.expense) || 0, income: Number(totals[date]?.income) || 0,
      planned: list.filter(({ kind }) => kind === 'recurring'), dividends: list.filter(({ kind }) => kind === 'dividend'),
    };
  });
}

export interface Ahead { count: number; amount: number; /** 外幣的固定收支不能直接相加，另外寫筆數。 */ foreign: number }
export interface Totals { expense: number; income: number; ahead: Ahead; aheadIncome: Ahead; /** 到期了還沒入帳的固定收支。 */ due: number }

/** 到今天為止的收支，和今天以後排好的。固定收支只是預計，不混進已經花掉的金額。 */
export function summarize(days: readonly Day[], today: string): Totals {
  const totals: Totals = { expense: 0, income: 0, ahead: { count: 0, amount: 0, foreign: 0 }, aheadIncome: { count: 0, amount: 0, foreign: 0 }, due: 0 };
  for (const day of days) {
    if (day.date <= today) {
      totals.expense += day.expense;
      totals.income += day.income;
      totals.due += day.planned.length;
      continue;
    }
    for (const kind of ['expense', 'income'] as const) {
      const ahead = kind === 'expense' ? totals.ahead : totals.aheadIncome;
      // 先記好的交易，用伺服器的每日合計（計入統計的台幣）。
      if (day[kind] > 0) { ahead.count += Math.max(1, day.events.filter((event) => event.kind === 'transaction' && event.type === kind).length); ahead.amount += day[kind]; }
      for (const event of day.planned.filter(({ type }) => type === kind)) {
        ahead.count += 1;
        if ((event.currency || 'TWD') === 'TWD') ahead.amount += Number(event.amount) || 0;
        else ahead.foreign += 1;
      }
    }
  }
  return totals;
}

/** 讀哪一段。同一段裡換日子時網址不變，不會重讀；看的是今天所在的那一段時就用今天。 */
export function anchorOf(day: string, view: CalendarView, today: string): string {
  const start = view === 'month' ? startOfMonth : (date: string) => startOfWeek(date) ?? date;
  return start(day) === start(today) ? today : start(day);
}

/** 換到前後一段時選哪一天：有今天就選今天，否則選第一天。 */
export function firstDay(anchor: string, view: CalendarView, today: string): string {
  const from = view === 'month' ? startOfMonth(anchor) : startOfWeek(anchor) ?? anchor;
  const to = view === 'month' ? endOfMonth(anchor) : null;
  const holdsToday = to ? today >= from && today <= to : startOfWeek(today) === from;
  return holdsToday ? today : from;
}

/** 今天以後排好的固定支出合計。外幣不能直接相加，不算。 */
export const plannedExpense = (day: Day) => day.planned.reduce((sum, event) => (event.type === 'expense' && (event.currency || 'TWD') === 'TWD' ? sum + (Number(event.amount) || 0) : sum), 0);

export const transactionId = (event: CalendarEvent) => event.id.replace(/^transaction:/, '');

/** 比這個還小就看不清楚，改寫成萬、億。 */
const LEAST = 9;

/**
 * 格子裡的金額：先寫完整，放不下就縮小字，小到看不清楚才改用萬、億。一定會寫出來，不會整個不見。
 * room 和 size 是 px。格子還沒量好（room 不是正數）時回傳 null。
 */
export function fitSum(value: number, sign: '−' | '+', room: number, size: number, hidden = false): { text: string; size: number } | null {
  if (!(room > 0)) return null;
  const at = (text: string) => ({ text, size: Math.min(size, Math.floor((size * room * 10) / (textWidth(text, size) * 0.92)) / 10) });
  if (hidden) return at(MASK);
  const rough = [value >= 1e7 && `${(value / 1e8).toFixed(1)}億`, value >= 1e8 && `${Math.round(value / 1e8)}億`, value >= 1e4 && `${Math.round(value / 1e4)}萬`].filter((text) => text !== false);
  const ways = [formatMoney(value), formatShort(value).replace(' ', ''), ...rough].map((text) => at(sign + text));
  return ways.find((way) => way.size >= LEAST) ?? ways.reduce((best, way) => (way.size > best.size ? way : best));
}
