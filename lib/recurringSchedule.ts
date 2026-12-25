// 固定收支的日期。規則和伺服器的 internal/recurring/schedule.go 相同，兩邊的測試用同一組日期。
import { addCalendarDays, isCalendarIsoDate } from './calendarDates';

export type Frequency = 'daily' | 'weekly' | 'monthly' | 'yearly';

export interface Schedule {
  frequency: string;
  startDate: string;
  /** 最後一次入帳的那一期，還沒入帳過是空的。 */
  lastGenerated?: string | null;
}

const pad = (value: number) => String(value).padStart(2, '0');
const lastDay = (year: number, month: number) => new Date(Date.UTC(year, month, 0)).getUTCDate();

/** month 可以是 13，會進到下一年。日子超過月底時用月底。 */
function clampDay(year: number, month: number, day: number): string {
  const y = year + Math.floor((month - 1) / 12), m = ((month - 1) % 12) + 1;
  return `${String(y).padStart(4, '0')}-${pad(m)}-${pad(Math.min(day, lastDay(y, m)))}`;
}

const fromMonday = (date: string) => (new Date(`${date}T00:00:00Z`).getUTCDay() + 6) % 7;

/**
 * prev 那一期的下一期，看不懂時是空字串。日子以 start 為準：1/31 開始的過了 2/28 之後是 3/31。
 * prev 所在的那一天、那一週、那個月或那一年都算處理過，也不會早於 start。
 */
export function nextPeriod(prev: string, frequency: string, start: string): string {
  if (!isCalendarIsoDate(prev)) return '';
  const anchored = isCalendarIsoDate(start), anchor = anchored ? start : prev;
  const [year, month] = prev.split('-').map(Number);
  let next: string;
  if (frequency === 'daily') next = addCalendarDays(prev, 1) ?? '';
  else if (frequency === 'weekly') next = addCalendarDays(prev, 7 - fromMonday(prev) + fromMonday(anchor)) ?? '';
  else if (frequency === 'monthly') next = clampDay(year, month + 1, Number(anchor.slice(8)));
  else if (frequency === 'yearly') next = clampDay(year + 1, Number(anchor.slice(5, 7)), Number(anchor.slice(8)));
  else return '';
  return anchored && next < start ? start : next;
}

/** 下一次要入帳的日期。 */
export function firstDue({ frequency, startDate, lastGenerated }: Schedule): string {
  if (lastGenerated) return nextPeriod(lastGenerated, frequency, startDate);
  return isCalendarIsoDate(startDate) && nextPeriod(startDate, frequency, startDate) ? startDate : '';
}

/** 從 first 開始接下來的幾次。 */
export function comingDates(first: string, { frequency, startDate }: Schedule, count: number): string[] {
  const dates: string[] = [];
  for (let date = first; date && dates.length < count; date = nextPeriod(date, frequency, startDate)) dates.push(date);
  return dates;
}

/** 還沒入帳、日期在 from 到 to 之間的每一期。 */
export function pendingBetween(schedule: Schedule, from: string, to: string, limit = 400): string[] {
  const dates: string[] = [];
  let guard = 0;
  for (let date = firstDue(schedule); date && date <= to && dates.length < limit && guard < 20_000; date = nextPeriod(date, schedule.frequency, schedule.startDate)) {
    if (date >= from) dates.push(date);
    guard += 1;
  }
  return dates;
}

/** 這個月裡已經入帳的期數。只看規則，不知道那一筆後來有沒有被刪掉。 */
export function postedInMonth({ frequency, startDate, lastGenerated }: Schedule, yearMonth: string): number {
  const first = `${yearMonth}-01`, [year, month] = yearMonth.split('-').map(Number);
  const last = clampDay(year, month, 31);
  if (!lastGenerated || !isCalendarIsoDate(startDate) || startDate > last || lastGenerated < first) return 0;
  // 從這個月以前的一期開始找，日期才會對齊規則。
  const before = frequency === 'yearly' ? `${year - 1}-06-15` : addCalendarDays(first, frequency === 'monthly' ? -1 : -7) ?? '';
  let count = 0;
  const until = lastGenerated < last ? lastGenerated : last;
  for (let date = startDate >= first ? startDate : nextPeriod(before, frequency, startDate); date && date <= until; date = nextPeriod(date, frequency, startDate)) {
    if (date >= first) count += 1;
  }
  return count;
}

const PER_YEAR: Record<string, number> = { daily: 365, weekly: 365 / 7, monthly: 12, yearly: 1 };
/** 平均一個月多少。每週的乘以一年的週數再除以 12。 */
export const perMonth = (amount: number, frequency: string) => (amount * (PER_YEAR[frequency] ?? 0)) / 12;

/** to 減 from 的天數。 */
export const daysApart = (from: string, to: string) => Math.round((Date.parse(`${to}T00:00:00Z`) - Date.parse(`${from}T00:00:00Z`)) / 86_400_000);
