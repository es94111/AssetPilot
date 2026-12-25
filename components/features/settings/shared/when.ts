'use client';

import { useCallback } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { partsInTz } from '@/lib/userTime';
import { useDates, useToday } from '../../plan/dates';

const two = (value: number) => String(value).padStart(2, '0');

/** 使用者時區的日期和時間：今天 14:32、12 月 3 日 09:05，不同年的加上年份。 */
export function useWhen() {
  const { t } = useT();
  const timezone = useCurrentUser().user?.timezone || 'Asia/Taipei';
  const today = useToday(timezone);
  const { day, away } = useDates(today);
  const dateOf = useCallback((at: number) => {
    const { year, month, day: date } = partsInTz(timezone, at);
    return `${year}-${two(month)}-${two(date)}`;
  }, [timezone]);
  const onDay = useCallback((at: number) => {
    const date = dateOf(at);
    return today && date === today ? t('ui.core.today') : today && away(date) === t('ui.plan.daysAgo', { days: 1 }) ? t('ui.core.yesterday') : day(date);
  }, [away, dateOf, day, t, today]);
  const when = useCallback((at: number) => {
    const { hour, minute } = partsInTz(timezone, at);
    return t('ui.settings.when', { day: onDay(at), time: `${two(hour)}:${two(minute)}` });
  }, [onDay, t, timezone]);
  return { when, onDay, day, dateOf, away, today, timezone };
}
