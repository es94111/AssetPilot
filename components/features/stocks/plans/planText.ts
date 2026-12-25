'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { weekdayOf, type Plan } from './plan';

/** `1/6 週三`，不是今年再加年份。 */
export function useDayText(today: string) {
  const { t } = useT();
  return (date: string) => `${date.slice(0, 4) === today.slice(0, 4) ? '' : `${date.slice(0, 4)}/`}${Number(date.slice(5, 7))}/${Number(date.slice(8))} ${t(`ui.invest.weekday.${(weekdayOf(date) + 1) % 7}`)}`;
}

/** 每月 16 日、每週三、每年 1/6。 */
export function useSchedule() {
  const { t } = useT();
  return ({ frequency, startDate }: Pick<Plan, 'frequency' | 'startDate'>) => {
    if (frequency === 'daily') return t('ui.invest.plan.everyDay');
    if (frequency === 'weekly') return t('ui.invest.plan.everyWeek', { day: t(`ui.invest.weekday.${(weekdayOf(startDate) + 1) % 7}`) });
    if (frequency === 'yearly') return t('ui.invest.plan.everyYear', { date: `${Number(startDate.slice(5, 7))}/${Number(startDate.slice(8))}` });
    return t('ui.invest.plan.everyMonth', { day: Number(startDate.slice(8)) });
  };
}
