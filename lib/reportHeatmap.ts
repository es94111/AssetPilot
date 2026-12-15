// 收支熱力圖（類似 GitHub 貢獻圖）的純計算模組。
// 不依賴瀏覽器、Next.js 或資料庫，方便以 node 直接測試；日期一律以 YYYY-MM-DD
// 字串與 UTC 運算處理，避免瀏覽器時區把日曆日期往前或往後推一天。
import Decimal from 'decimal.js';
import { addCalendarDays, isCalendarIsoDate } from './calendarDates';

export type HeatmapLevel = 0 | 1 | 2 | 3 | 4;

export const HEATMAP_LEVEL_COUNT = 4;

export interface HeatmapCell {
  date: string;
  /** 0 = 週日 … 6 = 週六，與網站行事曆一致以週日開頭。 */
  weekday: number;
  amount: number;
  level: HeatmapLevel;
  /** 為了補齊整週而出現、但不在查詢期間內的格子。 */
  inRange: boolean;
}

export interface HeatmapMonthLabel {
  weekIndex: number;
  year: number;
  /** 1–12 */
  month: number;
}

export interface HeatmapLevelRange {
  level: Exclude<HeatmapLevel, 0>;
  min: number;
  max: number;
}

export interface HeatmapModel {
  from: string;
  to: string;
  weeks: HeatmapCell[][];
  monthLabels: HeatmapMonthLabel[];
  levelRanges: HeatmapLevelRange[];
  total: number;
  activeDays: number;
  maxAmount: number;
  maxDate: string | null;
}

const DAY_MS = 24 * 60 * 60 * 1000;

function parseIsoDate(value: string): number {
  if (!isCalendarIsoDate(value)) throw new RangeError(`Invalid ISO date: ${value}`);
  return Date.parse(`${value}T00:00:00Z`);
}

function formatIsoDate(time: number): string {
  return new Date(time).toISOString().slice(0, 10);
}

export function addDays(date: string, days: number): string {
  const result = addCalendarDays(date, days);
  if (!result) throw new RangeError(`Invalid calendar offset: ${date}, ${days}`);
  return result;
}

export function weekdayOf(date: string): number {
  return new Date(parseIsoDate(date)).getUTCDay();
}

/** 以 GitHub 的方式取最近一年：結束於今天，往回 52 週並對齊到該週週日。 */
export function rollingYearRange(today: string): { from: string; to: string } {
  const start = addDays(today, -52 * 7);
  return { from: addDays(start, -weekdayOf(start)), to: today };
}

export function heatmapYears(today: string): number[] {
  const year = new Date(parseIsoDate(today)).getUTCFullYear();
  return Array.from({ length: 5 }, (_, index) => year - index);
}

export function calendarYearRange(year: number): { from: string; to: string } {
  const padded = String(year).padStart(4, '0');
  return { from: `${padded}-01-01`, to: `${padded}-12-31` };
}

/** 已排序陣列中符合條件（條件須為前段成立、後段不成立）的筆數，用二分搜尋。 */
function countWhere(sorted: number[], predicate: (value: number) => boolean) {
  let low = 0;
  let high = sorted.length;
  while (low < high) {
    const mid = (low + high) >>> 1;
    if (predicate(sorted[mid])) low = mid + 1;
    else high = mid;
  }
  return low;
}

/**
 * 依「百分位排名」決定深淺：金額越高、等級越高（越深），最高金額一定是最深色。
 * 用排名而非線性比例，是為了避免房租這類單筆大額讓其他日子全部變成最淺色。
 * 同額的日子取中間排名，固定的每日扣款不會因為天數多就被畫成和最高額一樣深。
 */
export function createHeatmapLeveler(amounts: number[]): (amount: number) => HeatmapLevel {
  const sorted = amounts.filter((value) => Number.isFinite(value) && value > 0).sort((a, b) => a - b);
  const count = sorted.length;
  return (amount: number) => {
    if (!Number.isFinite(amount) || amount <= 0 || count === 0) return 0;
    if (amount >= sorted[count - 1]) return HEATMAP_LEVEL_COUNT as HeatmapLevel;
    const below = countWhere(sorted, (value) => value < amount);
    const atOrBelow = countWhere(sorted, (value) => value <= amount);
    const midRank = (below + atOrBelow) / 2;
    const level = Math.ceil((midRank / count) * HEATMAP_LEVEL_COUNT);
    return Math.min(HEATMAP_LEVEL_COUNT, Math.max(1, level)) as HeatmapLevel;
  };
}

export function buildHeatmap(dailyMap: Record<string, unknown> | null | undefined, from: string, to: string): HeatmapModel {
  const fromTime = parseIsoDate(from);
  const toTime = parseIsoDate(to);
  if (fromTime > toTime) throw new RangeError('from must not be after to');

  const amounts = new Map<string, number>();
  for (const [date, raw] of Object.entries(dailyMap || {})) {
    if (date < from || date > to || !isCalendarIsoDate(date)) continue;
    if (typeof raw !== 'number' && !(typeof raw === 'string' && raw.trim())) continue;
    const amount = Number(raw);
    if (!Number.isFinite(amount) || amount < 0) continue;
    amounts.set(date, amount);
  }

  const levelOf = createHeatmapLeveler([...amounts.values()]);
  const gridStart = fromTime - new Date(fromTime).getUTCDay() * DAY_MS;
  const gridEnd = toTime + (6 - new Date(toTime).getUTCDay()) * DAY_MS;

  const weeks: HeatmapCell[][] = [];
  const monthLabels: HeatmapMonthLabel[] = [];
  const ranges = new Map<HeatmapLevel, { min: number; max: number }>();
  let total = new Decimal(0);
  let maxAmount = 0;
  let maxDate: string | null = null;
  let lastLabelMonth = '';

  for (let weekStart = gridStart; weekStart <= gridEnd; weekStart += 7 * DAY_MS) {
    const week: HeatmapCell[] = [];
    for (let weekday = 0; weekday < 7; weekday += 1) {
      const time = weekStart + weekday * DAY_MS;
      const date = formatIsoDate(time);
      const inRange = time >= fromTime && time <= toTime;
      const amount = inRange ? amounts.get(date) ?? 0 : 0;
      // 換算後可能捨入為零。保留最淺色與明細入口，等級 0 只代表沒有紀錄。
      const level = amount === 0 && amounts.has(date) ? 1 : levelOf(amount);
      if (level > 0) {
        const range = ranges.get(level);
        if (range) {
          range.min = Math.min(range.min, amount);
          range.max = Math.max(range.max, amount);
        } else {
          ranges.set(level, { min: amount, max: amount });
        }
        total = total.plus(new Decimal(String(amount)));
        if (maxDate === null || amount > maxAmount) {
          maxAmount = amount;
          maxDate = date;
        }
      }
      week.push({ date, weekday, amount, level, inRange });
    }
    // 月份標籤放在「含該月 1 日之後第一個週日」那一欄，和 GitHub 一樣避免擠在一起。
    const firstInRange = week.find((cell) => cell.inRange);
    if (firstInRange) {
      const monthKey = firstInRange.date.slice(0, 7);
      if (monthKey !== lastLabelMonth && (weeks.length === 0 || week[0].inRange)) {
        const label = { weekIndex: weeks.length, year: Number(monthKey.slice(0, 4)), month: Number(monthKey.slice(5, 7)) };
        // 第一欄若只剩月底幾天，讓位給下個月的標籤，避免兩個標籤重疊。
        const previous = monthLabels.at(-1);
        if (previous && label.weekIndex - previous.weekIndex < 3) monthLabels.pop();
        monthLabels.push(label);
        lastLabelMonth = monthKey;
      }
    }
    weeks.push(week);
  }

  const levelRanges: HeatmapLevelRange[] = [];
  for (let level = 1; level <= HEATMAP_LEVEL_COUNT; level += 1) {
    const range = ranges.get(level as HeatmapLevel);
    if (range) levelRanges.push({ level: level as HeatmapLevelRange['level'], ...range });
  }

  return {
    from,
    to,
    weeks,
    monthLabels,
    levelRanges,
    total: total.toNumber(),
    activeDays: amounts.size,
    maxAmount,
    maxDate,
  };
}
