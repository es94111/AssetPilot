'use client';

import { useCallback } from 'react';
import { formatMoney, MASK } from '@/components/charts/format';
import { useT } from '@/components/i18n/I18nProvider';
import { useHideAmounts } from '@/lib/displayPreferences';
import type { CalendarEvent } from '@/types/api';
import { weekKey } from '../home/format';
import { fitSum, plannedExpense, type Day } from './model';

/** 一個項目的名稱與說明。備註最能認出是哪一筆，沒有才寫分類。 */
export function useEventWords() {
  const { t } = useT();
  const title = useCallback((event: CalendarEvent) => {
    if (event.kind === 'dividend') return [event.stockName || event.stockSymbol, t('features.calendar.dividend')].filter(Boolean).join(' ');
    if (event.type.startsWith('transfer')) return event.note || t(event.type === 'transfer_in' ? 'ui.calendar.transferIn' : 'ui.calendar.transferOut');
    return event.note || event.categoryName || t(event.type === 'income' ? 'ui.chart.income' : 'ui.chart.expense');
  }, [t]);
  const detail = useCallback((event: CalendarEvent) => {
    if (event.kind === 'dividend') return [event.stockName && event.stockSymbol, event.note].filter(Boolean).join('・');
    const kind = event.type.startsWith('transfer') && event.note ? t(event.type === 'transfer_in' ? 'ui.calendar.transferIn' : 'ui.calendar.transferOut') : '';
    return [kind, event.note && event.categoryName, event.accountName, event.frequency && t(`features.recurring.frequencyLabels.${event.frequency}`)].filter(Boolean).join('・');
  }, [t]);
  return { title, detail };
}

/** 格子裡的金額與整格的報讀文字。 */
export function useDayWords(today: string) {
  const { t } = useT();
  const [hidden] = useHideAmounts();
  const fit = useCallback((value: number, sign: '−' | '+', room: number, size: number) => fitSum(value, sign, room, size, hidden), [hidden]);
  const say = useCallback((value: number) => (hidden ? MASK : formatMoney(value)), [hidden]);
  const name = useCallback((date: string) => t('ui.chart.day', { month: Number(date.slice(5, 7)), day: Number(date.slice(8)), week: t(weekKey(date)) }), [t]);
  const speak = useCallback((day: Day) => [
    name(day.date) + (day.date === today ? ` ${t('ui.core.today')}` : ''),
    day.expense > 0 && `${t('ui.chart.expense')} ${say(day.expense)}`, day.income > 0 && `${t('ui.chart.income')} ${say(day.income)}`,
    day.planned.length > 0 && t(day.date > today ? 'ui.calendar.plannedCount' : 'ui.calendar.dueCount', { count: day.planned.length }) + (plannedExpense(day) > 0 ? ` ${say(plannedExpense(day))}` : ''),
    day.dividends.length > 0 && t('features.calendar.dividendCount', { count: day.dividends.length }),
    !day.events.length && t('ui.calendar.noEvents'),
  ].filter(Boolean).join('，'), [name, say, t, today]);
  return { fit, name, speak };
}
