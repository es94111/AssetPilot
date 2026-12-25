'use client';

import { useCallback } from 'react';
import { formatMoney, MASK } from '@/components/charts/format';
import { useT } from '@/components/i18n/I18nProvider';
import { useHideAmounts } from '@/lib/displayPreferences';

const DAY = 86_400_000;
const time = (date: string) => Date.parse(`${date}T00:00:00Z`);

/** 今天、昨天、明天，其他寫 12/20，不同年再加年份。 */
export function useDayName() {
  const { t } = useT();
  return useCallback((date: string, today: string) => {
    const away = Math.round((time(date) - time(today)) / DAY);
    if (away === 0) return t('ui.core.today');
    if (away === -1) return t('ui.core.yesterday');
    if (away === 1) return t('ui.core.tomorrow');
    const short = shortDate(date);
    return date.slice(0, 4) === today.slice(0, 4) ? short : `${date.slice(0, 4)}/${short}`;
  }, [t]);
}

export const shortDate = (date: string) => `${Number(date.slice(5, 7))}/${Number(date.slice(8, 10))}`;

const WEEK = ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat'] as const;
export const weekKey = (date: string) => `ui.chart.week.${WEEK[new Date(time(date)).getUTCDay()]}`;

/** 句子裡的金額。單獨顯示的金額用 <Money>。 */
export function useSay() {
  const [hidden] = useHideAmounts();
  return useCallback((value: number, currency = 'TWD') => (hidden ? MASK : formatMoney(value, currency === 'TWD' ? undefined : { currency, symbol: true })), [hidden]);
}
