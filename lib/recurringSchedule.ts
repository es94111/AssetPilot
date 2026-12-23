export type RecurringFrequency = 'daily' | 'weekly' | 'monthly' | 'yearly';

/** 每月與每年的日子以起始日為準，1/31 開始的過了 2/28 之後是 3/31。沒有起始日時沿用 prevIsoDate 的日子。 */
export function getNextRecurringDate(prevIsoDate: string, freq: string, startDate = ''): string | null {
  const match = String(prevIsoDate).match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!match) return null;
  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  const parsed = new Date(Date.UTC(year, month - 1, day));
  if (
    parsed.getUTCFullYear() !== year
    || parsed.getUTCMonth() !== month - 1
    || parsed.getUTCDate() !== day
  ) return null;

  if (freq === 'daily' || freq === 'weekly') {
    const date = new Date(Date.UTC(year, month - 1, day));
    date.setUTCDate(date.getUTCDate() + (freq === 'daily' ? 1 : 7));
    return date.toISOString().slice(0, 10);
  }
  if (freq !== 'monthly' && freq !== 'yearly') return null;
  const [, anchorMonth, anchorDay] = addDaysToIsoDate(startDate, 0)
    ? startDate.split('-').map(Number)
    : [year, month, day];
  const [nextYear, nextMonth] = freq === 'yearly' ? [year + 1, anchorMonth]
    : month === 12 ? [year + 1, 1] : [year, month + 1];
  const lastDay = new Date(Date.UTC(nextYear, nextMonth, 0)).getUTCDate();
  return `${nextYear}-${String(nextMonth).padStart(2, '0')}-${String(Math.min(anchorDay, lastDay)).padStart(2, '0')}`;
}

/**
 * 修改起始日或週期之後的 last_generated。last 所在的那一天、那一週、那個月或那一年都算入帳過，
 * 換算成同一期裡新的日子，下一期才會照新的日子。新的起始日在更後面的期間時回傳 null，從起始日開始。
 */
export function rescheduleLastGenerated(
  last: string | null | undefined,
  freq: string,
  startDate: string,
): string | null {
  if (!last || !addDaysToIsoDate(last, 0)) return null;
  if (!addDaysToIsoDate(startDate, 0)) return last;
  const [year, month] = last.split('-').map(Number);
  const [, startMonth, startDay] = startDate.split('-').map(Number);
  const fromMonday = (date: string) => (new Date(`${date}T00:00:00Z`).getUTCDay() + 6) % 7;
  const fit = (mo: number) => {
    const lastDay = new Date(Date.UTC(year, mo, 0)).getUTCDate();
    return `${last.slice(0, 4)}-${String(mo).padStart(2, '0')}-${String(Math.min(startDay, lastDay)).padStart(2, '0')}`;
  };
  let moved: string | null = last;
  if (freq === 'weekly') moved = addDaysToIsoDate(last, fromMonday(startDate) - fromMonday(last));
  else if (freq === 'monthly') moved = fit(month);
  else if (freq === 'yearly') moved = fit(startMonth);
  return moved && moved >= startDate ? moved : null;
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
