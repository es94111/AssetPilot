export type CalendarView = 'month' | 'week';

export interface CalendarRange {
  from: string;
  to: string;
}

interface IsoDateParts {
  year: number;
  month: number;
  day: number;
}

function parseIsoDate(value: unknown): IsoDateParts | null {
  if (typeof value !== 'string') return null;
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
  if (!match) return null;
  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  const date = new Date(Date.UTC(2000, 0, 1));
  date.setUTCFullYear(year, month - 1, day);
  if (date.getUTCFullYear() !== year || date.getUTCMonth() !== month - 1 || date.getUTCDate() !== day) return null;
  return { year, month, day };
}

function isoDate(date: Date): string | null {
  const year = date.getUTCFullYear();
  if (year < 0 || year > 9999) return null;
  return `${String(year).padStart(4, '0')}-${String(date.getUTCMonth() + 1).padStart(2, '0')}-${String(date.getUTCDate()).padStart(2, '0')}`;
}

export function isCalendarIsoDate(value: unknown): value is string {
  return parseIsoDate(value) !== null;
}

export function addCalendarDays(value: string, days: number): string | null {
  const parts = parseIsoDate(value);
  if (!parts || !Number.isInteger(days)) return null;
  const date = new Date(Date.UTC(2000, 0, 1));
  date.setUTCFullYear(parts.year, parts.month - 1, parts.day);
  date.setUTCDate(date.getUTCDate() + days);
  return isoDate(date);
}

/** 一週從星期一開始。全站的「本週」都用這個。日期無效時是 null。 */
export function startOfWeek(value: string): string | null {
  const parts = parseIsoDate(value);
  if (!parts) return null;
  const weekday = new Date(Date.UTC(2000, 0, 1));
  weekday.setUTCFullYear(parts.year, parts.month - 1, parts.day);
  return addCalendarDays(value, -((weekday.getUTCDay() + 6) % 7));
}

const monthOffset = (value: string, offset: number) => {
  const [year, month] = value.split('-').map(Number);
  const index = year * 12 + month - 1 + offset;
  return `${String(Math.floor(index / 12)).padStart(4, '0')}-${String((index % 12) + 1).padStart(2, '0')}`;
};
/** 那個月的 1 日，offset 是往後幾個月。value 要是有效的日期。 */
export const startOfMonth = (value: string, offset = 0) => `${monthOffset(value, offset)}-01`;
/** 那個月的最後一天。 */
export const endOfMonth = (value: string, offset = 0) => addCalendarDays(startOfMonth(value, offset + 1), -1)!;

/** 行事曆要畫的日期：月是從星期一開始的 6 週，週是星期一到星期日。 */
export function getCalendarRange(anchor: string, view: CalendarView): CalendarRange | null {
  if (!isCalendarIsoDate(anchor) || (view !== 'month' && view !== 'week')) return null;
  const from = startOfWeek(view === 'month' ? startOfMonth(anchor) : anchor);
  const to = from && addCalendarDays(from, view === 'month' ? 41 : 6);
  return from && to ? { from, to } : null;
}

export function listCalendarDates(range: CalendarRange): string[] {
  const start = parseIsoDate(range.from);
  const end = parseIsoDate(range.to);
  if (!start || !end || range.from > range.to) return [];

  const dates: string[] = [];
  let current = range.from;
  while (current <= range.to && dates.length < 43) {
    dates.push(current);
    const next = addCalendarDays(current, 1);
    if (!next) break;
    current = next;
  }
  return dates;
}

export function shiftCalendarAnchor(anchor: string, view: CalendarView, direction: -1 | 1): string | null {
  const parts = parseIsoDate(anchor);
  if (!parts) return null;
  const date = new Date(Date.UTC(2000, 0, 1));
  date.setUTCFullYear(parts.year, parts.month - 1, view === 'month' ? 1 : parts.day);
  date.setUTCDate(date.getUTCDate() + (view === 'month' ? 0 : 7) * direction);
  if (view === 'month') date.setUTCMonth(date.getUTCMonth() + direction);
  return isoDate(date);
}
