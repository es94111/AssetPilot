export type RecurringFrequency = 'daily' | 'weekly' | 'monthly' | 'yearly';

/**
 * prevIsoDate 那一期的下一期。日子以起始日為準，1/31 開始的過了 2/28 之後是 3/31。
 *
 * prevIsoDate 是實際處理到的日期，改過起始日或週期也不會改寫：它所在的那一天、那一週、那個月或那一年都算處理過，
 * 新的日子從下一期開始，也不會早於起始日。所以改錯再改回來，不會重複入帳，也不會漏記。
 * 沒有起始日時沿用 prevIsoDate 的日子。定期定額的 getNextStockRecurringDate 是同一規則。
 */
export function getNextRecurringDate(prevIsoDate: string, freq: string, startDate = ''): string | null {
  if (!addDaysToIsoDate(prevIsoDate, 0)) return null;
  const [year, month] = prevIsoDate.split('-').map(Number);
  const anchored = Boolean(addDaysToIsoDate(startDate, 0));
  const anchor = anchored ? startDate : prevIsoDate;
  const [, anchorMonth, anchorDay] = anchor.split('-').map(Number);
  const fromMonday = (date: string) => (new Date(`${date}T00:00:00Z`).getUTCDay() + 6) % 7;
  const fit = (y: number, mo: number) => {
    const lastDay = new Date(Date.UTC(y, mo, 0)).getUTCDate();
    return `${y}-${String(mo).padStart(2, '0')}-${String(Math.min(anchorDay, lastDay)).padStart(2, '0')}`;
  };
  let next: string | null = null;
  if (freq === 'daily') next = addDaysToIsoDate(prevIsoDate, 1);
  else if (freq === 'weekly') next = addDaysToIsoDate(prevIsoDate, 7 - fromMonday(prevIsoDate) + fromMonday(anchor));
  else if (freq === 'monthly') next = month === 12 ? fit(year + 1, 1) : fit(year, month + 1);
  else if (freq === 'yearly') next = fit(year + 1, anchorMonth);
  return next && anchored && next < startDate ? startDate : next;
}

/** 恢復暫停的計畫時，今天以前的期數都算跳過。回傳跳過之後的進度，scheduled 是目前的下一期。 */
export function skipPeriodsBefore(
  today: string,
  progress: string | null,
  scheduled: string | null,
  next: (period: string) => string | null,
): string | null {
  while (scheduled && scheduled < today) {
    progress = scheduled;
    scheduled = next(scheduled);
  }
  return progress;
}

export function addDaysToIsoDate(isoDate: string, days: number): string | null {
  const match = String(isoDate).match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!match || !Number.isInteger(days)) return null;
  const date = new Date(Date.UTC(Number(match[1]), Number(match[2]) - 1, Number(match[3])));
  if (
    date.getUTCFullYear() !== Number(match[1])
    || date.getUTCMonth() !== Number(match[2]) - 1
    || date.getUTCDate() !== Number(match[3])
  ) return null;
  date.setUTCDate(date.getUTCDate() + days);
  return date.toISOString().slice(0, 10);
}

export function listRecurringDatesInWindow(input: {
  startDate: string;
  lastGenerated?: string | null;
  frequency: string;
  afterDate: string;
  throughDate: string;
  maxOccurrences?: number;
}): string[] {
  if (!addDaysToIsoDate(input.afterDate, 0) || !addDaysToIsoDate(input.throughDate, 0)) return [];
  const maxOccurrences = Math.max(1, Math.min(input.maxOccurrences ?? 400, 10_000));
  let nextDate = input.lastGenerated
    ? getNextRecurringDate(input.lastGenerated, input.frequency, input.startDate)
    : addDaysToIsoDate(input.startDate, 0);
  let advances = 0;

  while (nextDate && nextDate <= input.afterDate && advances < 10_000) {
    nextDate = getNextRecurringDate(nextDate, input.frequency, input.startDate);
    advances += 1;
  }
  if (advances >= 10_000) return [];

  const dates: string[] = [];
  while (nextDate && nextDate <= input.throughDate && dates.length < maxOccurrences) {
    dates.push(nextDate);
    nextDate = getNextRecurringDate(nextDate, input.frequency, input.startDate);
  }
  return dates;
}
