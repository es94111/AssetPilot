import { shiftDays } from '../shared/model';

export const PERIODS = ['month', 'quarter', 'half', 'ytd', 'year', 'all'] as const;
export type Period = (typeof PERIODS)[number];

/** 幾個月前的同一天。那個月沒有這一天時用月底。 */
export function monthsBefore(date: string, months: number): string {
  const [year, month, day] = date.split('-').map(Number);
  const last = new Date(Date.UTC(year, month - months, 0)).getUTCDate();
  return new Date(Date.UTC(year, month - 1 - months, Math.min(day, last))).toISOString().slice(0, 10);
}

/** 期間從哪一天開始。全部是從第一次買進的前一週開始，伺服器最多給 60 個月。 */
export function periodStart(period: Period, today: string, firstTrade: string): string {
  if (period === 'ytd') return `${today.slice(0, 4)}-01-01`;
  if (period === 'all') {
    const start = shiftDays(firstTrade, -7), limit = `${monthsBefore(today, 59).slice(0, 7)}-01`;
    return start < limit ? limit : start;
  }
  return monthsBefore(today, { month: 1, quarter: 3, half: 6, year: 12 }[period]);
}

/** 期間內的收盤價。現價比最後一根新時補上去，圖和上面的現價才會一致。 */
export function chartPoints(candles: readonly { date: string; close: number }[], from: string, latest: { date: string; close: number } | null) {
  const points = candles.filter((candle) => candle.date >= from && candle.close > 0);
  if (latest && points.length && latest.date > points[points.length - 1].date) points.push(latest);
  return { dates: points.map((point) => point.date), values: points.map((point) => point.close) };
}
