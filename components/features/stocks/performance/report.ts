// 績效頁的期間與結論。數字全部是伺服器算的（server/internal/stockperf），這裡只決定怎麼說。不碰畫面，直接用 node 測試。
import { isDate, shiftDays } from '../shared/model';

type Num = string | number | null | undefined;
export interface PerformanceSummary {
  startValue: Num; endValue: Num; contributions: Num; withdrawals: Num; netFlow: Num;
  totalGain: Num; realizedPl: Num; unrealizedChange: Num; dividends: Num; feesAndTaxes: Num;
}
export interface PerformanceFlow { date: string; stockId: string; symbol: string; kind: string; direction: 'in' | 'out'; amount: Num }
export interface PerformanceReport {
  currency: string;
  summary: PerformanceSummary;
  xirr: { status: string; rate?: Num } | null;
  twr: { status: string; twr: Num } | null;
  benchmark: { available: boolean; meta: { symbol: string; dividendsReinvested?: boolean }; reason: string | null; return: Num; difference: Num } | null;
  trend: { date: string; marketValue: Num; netContributions: Num }[];
  flows: PerformanceFlow[] | null;
  missingPrices: { date: string; symbol: string }[] | null;
  fx: { status: string; baseCurrency: string; rate: Num; summary: PerformanceSummary | null } | null;
  availableCurrencies?: string[];
}

export function asReport(data: unknown): PerformanceReport | null {
  const reply = data as Partial<PerformanceReport> | null;
  return reply?.summary && typeof reply.summary === 'object' && Array.isArray(reply.trend) && typeof reply.currency === 'string' ? reply as PerformanceReport : null;
}

/** 伺服器用文字傳小數。不知道的是 null，不會變成 0。 */
export function num(value: Num): number | null {
  if (value === null || value === undefined || value === '') return null;
  const parsed = Number(value);
  return Number.isFinite(parsed) ? parsed : null;
}
/** 0.0312 → 3.12 */
export const percent = (value: Num) => { const ratio = num(value); return ratio === null ? null : Math.round(ratio * 10_000) / 100; };

export const PERIODS = ['1m', '3m', '6m', 'ytd', '1y', '3y'] as const;
export type Period = (typeof PERIODS)[number];
const DAYS: Record<Exclude<Period, 'ytd'>, number> = { '1m': 30, '3m': 90, '6m': 180, '1y': 365, '3y': 1095 };
export const periodFrom = (period: Period, today: string) => (period === 'ytd' ? `${today.slice(0, 4)}-01-01` : shiftDays(today, -DAYS[period]));

/** 伺服器最多一次算 3 年。 */
export const MAX_DAYS = 1096;
export type RangeError = 'date' | 'reversed' | 'long';
export function checkRange(from: string, to: string): RangeError | null {
  if (!isDate(from) || !isDate(to)) return 'date';
  if (from > to) return 'reversed';
  return shiftDays(from, MAX_DAYS) < to ? 'long' : null;
}

export interface Range { period: Period | 'custom'; from: string; to: string }
/** 網址上的期間。舊網址沒有這些，看近一年。自訂的日期不對時也看近一年。 */
export function readRange(period: string | null, from: string | null, to: string | null, today: string): Range {
  if (period === 'custom' && from && to && !checkRange(from, to)) return { period: 'custom', from, to };
  const known = (PERIODS as readonly string[]).includes(period ?? '') ? period as Period : '1y';
  return { period: known, from: periodFrom(known, today), to: today };
}

/**
 * 走勢圖的兩條線。伺服器的 netContributions 從這段期間的 0 開始，加上開始那天的市值，
 * 兩條線的差距才會剛好是這段期間的賺賠（結束市值 − 開始市值 − 淨投入）。不知道開始的市值就照原本的畫。
 */
export function trendLines(report: PerformanceReport) {
  const start = num(report.summary.startValue);
  return {
    dates: report.trend.map((point) => point.date), values: report.trend.map((point) => num(point.marketValue)),
    paid: report.trend.map((point) => { const net = num(point.netContributions); return net === null ? null : Math.round((net + (start ?? 0)) * 100) / 100; }),
    exact: start !== null,
  };
}

export type Verdict =
  /** 比大盤多或少幾個百分點。 */
  | { kind: 'more' | 'less' | 'same'; points: number }
  /** 沒有大盤可以比，只說自己的。 */
  | { kind: 'alone'; gain: number }
  | { kind: 'unknown' };
/** 頁首的一句話：先看和大盤差多少，沒有的話只說賺賠。 */
export function verdictOf(report: PerformanceReport): Verdict {
  const gap = report.benchmark?.available ? percent(report.benchmark.difference) : null;
  if (gap !== null) {
    const points = Math.round(Math.abs(gap) * 10) / 10;
    return { kind: points === 0 ? 'same' : gap > 0 ? 'more' : 'less', points };
  }
  const gain = num(report.summary.totalGain);
  return gain === null ? { kind: 'unknown' } : { kind: 'alone', gain };
}
