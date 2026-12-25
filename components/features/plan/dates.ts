'use client';

import { useCallback, useSyncExternalStore } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { daysApart } from '@/lib/recurringSchedule';
import { todayInUserTz } from '@/lib/userTime';

const watchClock = (notify: () => void) => {
  const timer = window.setInterval(notify, 30_000);
  document.addEventListener('visibilitychange', notify);
  return () => {
    window.clearInterval(timer);
    document.removeEventListener('visibilitychange', notify);
  };
};

/** 帳本時區的今天，過了午夜會自己換。網頁是預先產生的，接手前是空字串。 */
export function useToday(timezone: string): string {
  return useSyncExternalStore(watchClock, () => todayInUserTz(timezone), () => '');
}

/** 日期的寫法。同一年不寫年份。 */
export function useDates(today: string) {
  const { t } = useT();
  const day = useCallback((date: string) => {
    const [year, month, date_] = date.split('-').map(Number);
    return t(date.slice(0, 4) === today.slice(0, 4) ? 'ui.plan.day' : 'ui.plan.dayYear', { year, month, day: date_ });
  }, [t, today]);
  /** 快到的日期。十個月內不會弄錯是哪一年，跨年也不寫年份。和 App 的 planSoon 相同。 */
  const soon = useCallback((date: string) => {
    const days = daysApart(today, date), [, month, date_] = date.split('-').map(Number);
    return days >= 0 && days <= 300 ? t('ui.plan.day', { month, day: date_ }) : day(date);
  }, [t, today, day]);
  const month = useCallback((date: string) => {
    const [year, number] = date.split('-').map(Number);
    return t(date.slice(0, 4) === today.slice(0, 4) ? 'ui.plan.month' : 'ui.plan.monthYear', { year, month: number });
  }, [t, today]);
  /** 今天、明天、3 天後；過去的寫 3 天前。 */
  const away = useCallback((date: string) => {
    const days = daysApart(today, date);
    if (days === 0) return t('ui.core.today');
    if (days === 1) return t('ui.core.tomorrow');
    return days > 0 ? t('ui.home.upcoming.days', { days }) : t('ui.plan.daysAgo', { days: -days });
  }, [t, today]);
  /** 多久。兩年以上寫成幾年，「145 個月」看不出來有多長。 */
  const span = useCallback((months: number) => (months < 24 ? t('ui.plan.months', { count: months }) : t('ui.plan.years', { count: Math.round(months / 12) })), [t]);
  return { day, soon, month, away, span };
}
