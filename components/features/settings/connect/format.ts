'use client';

import { useCallback } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { partsInTz } from '@/lib/userTime';

const two = (value: number) => String(value).padStart(2, '0');
const DAY = 86_400_000;

/** 今天寫時間，今年寫月日加時間，更早或更晚的寫完整日期。 */
export function whenText(iso: string, timezone: string, now: number, today: string) {
  const then = partsInTz(timezone, Date.parse(iso)), current = partsInTz(timezone, now), time = `${two(then.hour)}:${two(then.minute)}`;
  if (then.year !== current.year) return `${then.year}/${then.month}/${then.day}`;
  return then.month === current.month && then.day === current.day ? `${today} ${time}` : `${then.month}/${then.day} ${time}`;
}

/** 還有幾天到期，不到一天算 0。沒有期限是 null。 */
export const daysLeft = (iso: string | null, now: number) => (iso ? Math.floor((Date.parse(iso) - now) / DAY) : null);

export function useWhen() {
  const { t } = useT();
  const { timezone } = useActiveLedger();
  return useCallback((iso: string) => whenText(iso, timezone, Date.now(), t('ui.core.today')), [t, timezone]);
}

/** 用不到時間的日期，例如到期日。 */
export function useDay() {
  const { timezone } = useActiveLedger();
  return useCallback((iso: string) => { const { year, month, day } = partsInTz(timezone, Date.parse(iso)); return `${year}/${month}/${day}`; }, [timezone]);
}

/** 期限的選項換成到期時間。自己選日期時，用到那天結束。 */
export function expiryOf(choice: string, date: string, now: number): string | undefined {
  if (choice === 'none') return undefined;
  if (choice === 'custom') return new Date(`${date}T23:59:59`).toISOString();
  return new Date(now + Number(choice) * DAY).toISOString();
}
