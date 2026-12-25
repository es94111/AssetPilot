// 熱力圖的日期範圍。日期一律以 YYYY-MM-DD 字串與 UTC 運算處理，不受瀏覽器時區影響。
// 深淺的分級在 lib/chartScale.ts 的 rankLevels，和首頁的每日消費相同。
import { addCalendarDays, isCalendarIsoDate, startOfWeek } from './calendarDates';

function parseIsoDate(value: string): number {
  if (!isCalendarIsoDate(value)) throw new RangeError(`Invalid ISO date: ${value}`);
  return Date.parse(`${value}T00:00:00Z`);
}

export function addDays(date: string, days: number): string {
  const result = addCalendarDays(date, days);
  if (!result) throw new RangeError(`Invalid calendar offset: ${date}, ${days}`);
  return result;
}

export function weekdayOf(date: string): number {
  return new Date(parseIsoDate(date)).getUTCDay();
}

/** 最近一年：結束於今天，往回 52 週並對齊到那一週的星期一。 */
export function rollingYearRange(today: string): { from: string; to: string } {
  return { from: startOfWeek(addDays(today, -52 * 7))!, to: today };
}

export function heatmapYears(today: string): number[] {
  const year = new Date(parseIsoDate(today)).getUTCFullYear();
  return Array.from({ length: 5 }, (_, index) => year - index);
}

export function calendarYearRange(year: number): { from: string; to: string } {
  const padded = String(year).padStart(4, '0');
  return { from: `${padded}-01-01`, to: `${padded}-12-31` };
}
