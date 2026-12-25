import { partsInTz } from '@/lib/userTime';

export const two = (value: number) => String(value).padStart(2, '0');

/** 某個時間在帳本時區是哪一天，`2026-12-24`。 */
export function dayIn(timezone: string, at: number) {
  const { year, month, day } = partsInTz(timezone, at);
  return `${year}-${two(month)}-${two(day)}`;
}

/** 伺服器給的時間有毫秒、數字文字與 ISO 三種。看不懂時是 0。 */
export function toMs(value: number | string | null | undefined): number {
  if (!value) return 0;
  const at = typeof value === 'number' || /^\d+$/.test(value) ? Number(value) : Date.parse(value);
  return Number.isFinite(at) ? at : 0;
}

/** 帳本時區的某一天從什麼時候開始，換成伺服器比對用的 UTC 文字。夏令時間換日的那天也對。 */
export function dayStart(timezone: string, day: string): string {
  const [year, month, date] = day.split('-').map(Number);
  let at = Date.UTC(year, month - 1, date);
  for (let round = 0; round < 2; round += 1) {
    const local = partsInTz(timezone, at);
    at += Date.UTC(year, month - 1, date) - Date.UTC(local.year, local.month - 1, local.day, local.hour, local.minute);
  }
  return new Date(at).toISOString();
}
