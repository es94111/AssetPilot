'use client';

import { useCallback } from 'react';
import { formatTiny, MASK } from '@/components/charts/format';
import { useT } from '@/components/i18n/I18nProvider';
import { useHideAmounts } from '@/lib/displayPreferences';
import { rangeText } from '../transactions/list/filters';
import { weekKey } from '../home/format';
import { describeComparison, describeRange, type Comparison, type Kind, type Period, type Range } from './model';

/** 放在「比」「和」後面時，數字開頭的前面空一格：「和 9 月比」。 */
export const after = (name: string) => (/^\d/.test(name) ? ` ${name}` : name);

/** 報表共用的句子。金額跟著幣別，隱藏金額時一起遮住。 */
export function useReportWords(currency: string, today: string) {
  const { t } = useT();
  const [hidden] = useHideAmounts();
  const say = useCallback((value: number) => (hidden ? MASK : formatTiny(value, currency)), [currency, hidden]);
  const day = useCallback((date: string) => t('ui.chart.day', { month: Number(date.slice(5, 7)), day: Number(date.slice(8)), week: t(weekKey(date)) }), [t]);
  const month = useCallback((id: string) => t(id.slice(0, 4) === today.slice(0, 4) ? 'ui.reports.when.month' : 'ui.reports.when.monthOfYear', { year: Number(id.slice(0, 4)), month: Number(id.slice(5, 7)) }), [t, today]);
  const when = useCallback((period: Period, range: Range) => {
    const { id, vars } = describeRange(period, range, today);
    return id === 'range' ? rangeText(range.from, range.to, today) : t(`ui.reports.when.${id}`, vars);
  }, [t, today]);
  /** 和哪一段比，例如「上月同期」「10 月」。 */
  const than = useCallback((range: Range, comparison: Comparison) => {
    const { id, vars } = describeComparison(range, comparison, today);
    return t(`ui.reports.than.${id}`, vars);
  }, [t, today]);
  /** 「比上月同期多花 3,590」。 */
  const compare = useCallback((kind: Kind, name: string, change: number) => {
    if (!change) return t('ui.reports.change.same', { than: after(name) });
    return t(`ui.reports.change.${kind}${change > 0 ? 'More' : 'Less'}`, { than: after(name), amount: say(Math.abs(change)) });
  }, [say, t]);
  return { t, hidden, say, day, month, when, than, compare };
}
