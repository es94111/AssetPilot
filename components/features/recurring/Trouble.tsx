'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { useDates } from '../plan/dates';
import { Notice } from '../plan/parts';
import type { Item } from './model';

/** 為什麼沒有自動記帳，說清楚原因和怎麼處理。 */
export function useTrouble(today: string) {
  const { t } = useT();
  const { day } = useDates(today);
  return ({ group, problem, missed }: Item, canWrite: boolean): string => {
    const late = missed.length > 1 ? t('ui.recurring.missedMany', { count: missed.length, date: day(missed[0]) }) : missed.length ? t('ui.recurring.missedOne', { date: day(missed[0]) }) : '';
    if (group === 'missed') return late;
    return [t(`ui.recurring.problem.${problem ?? 'unknown'}`), canWrite ? t(`ui.recurring.fix.${problem ?? 'unknown'}`) : '', late].filter(Boolean).join('');
  };
}

export function Trouble({ item, today, canWrite, busy, onFix, onCatchUp }: { item: Item; today: string; canWrite: boolean; busy: boolean; onFix: () => void; onCatchUp: () => void }) {
  const { t } = useT();
  const text = useTrouble(today)(item, canWrite), fix = item.group === 'stopped';
  return (
    <Notice action={canWrite ? <Button type="button" variant="outline" size="sm" loading={busy} onClick={fix ? onFix : onCatchUp}>{t(fix ? 'ui.recurring.fixNow' : 'ui.recurring.catchUp')}</Button> : undefined}>
      {text}
    </Notice>
  );
}
