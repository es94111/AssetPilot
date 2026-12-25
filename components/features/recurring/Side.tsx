'use client';

import Link from 'next/link';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card, CardHeader } from '@/components/ui/Card';
import { Money } from '@/components/ui/Money';
import { useSay } from '../home/format';
import { useDates } from '../plan/dates';
import { Facts } from '../plan/parts';
import type { Suggestion } from './model';

interface SumProps { month: { expense: number; income: number; excluded: number }; week: { count: number; expense: number; income: number }; budget: number }

/** 平均每月固定花多少、吃掉多少預算、這幾天要付多少。 */
export function Summary({ month, week, budget }: SumProps) {
  const { t } = useT();
  const say = useSay();
  const parts = [week.expense ? t('ui.home.upcoming.out', { amount: say(week.expense) }) : '', week.income ? t('ui.home.upcoming.in', { amount: say(week.income) }) : ''].filter(Boolean).join('，');
  return (
    <Card data-part="sum" aria-labelledby="recurring-sum" className="desktop:p-6">
      <h2 id="recurring-sum" className="type-section text-text2">{t('ui.recurring.sum.title')}</h2>
      <p className="type-amount-large mt-1"><Money fit value={month.expense} symbol /></p>
      {budget > 0 && month.expense > 0 && (
        <p className="type-body text-text2"><Link href="/finance/budget" className="inline-flex min-h-11 items-center font-medium text-accent-text underline-offset-4 hover:underline">{month.expense > budget ? t('ui.recurring.sum.over', { amount: say(month.expense - budget) }) : t('ui.recurring.sum.share', { percent: Math.round(month.expense / budget * 100) })}</Link></p>
      )}
      <Facts className="mt-3" items={[
        { label: t('ui.recurring.sum.income'), value: <Money value={month.income} symbol /> },
        { label: t('ui.recurring.soon'), value: t('ui.recurring.sum.count', { count: week.count }), note: parts || undefined },
      ]} />
      <p className="type-sub mt-4 text-text2">{t('ui.recurring.sum.note')}{month.excluded > 0 && t('ui.recurring.sum.excluded', { count: month.excluded })}</p>
    </Card>
  );
}

/** 從以前的交易看出來的重複收支。按了只會帶入表單。 */
export function Found({ items, today, canWrite, busy, onCreate, onDismiss }: { items: readonly Suggestion[]; today: string; canWrite: boolean; busy: string; onCreate: (item: Suggestion) => void; onDismiss: (item: Suggestion) => void }) {
  const { t } = useT();
  const { day } = useDates(today);
  if (!items.length) return null;
  return (
    <Card data-part="found" padded={false} aria-labelledby="recurring-found">
      <CardHeader id="recurring-found" title={t('ui.recurring.found.title')} className="px-4 pt-4 pb-1 tablet:px-5 tablet:pt-5 desktop:px-6" />
      <p className="type-body px-4 text-pretty text-text2 tablet:px-5 desktop:px-6">{t('ui.recurring.found.hint')}</p>
      <ul className="px-4 pb-2 tablet:px-5 desktop:px-6">
        {items.map((item) => {
          const name = item.sampleNote || item.categoryName || t(item.type === 'income' ? 'features.common.income' : 'features.common.expense');
          return (
            <li key={item.signature} className="border-b border-line py-4 last:border-b-0">
              <div className="flex flex-wrap items-baseline justify-between gap-x-3">
                <b className="type-row min-w-0 font-medium [overflow-wrap:anywhere]">{name}</b>
                <span className="type-amount-row"><Money value={item.amount} kind={item.type === 'income' ? 'income' : 'expense'} /></span>
              </div>
              <p className="type-sub text-text2">
                {[t(`features.recurring.frequencyLabels.${item.frequency}`), item.sampleNote ? item.categoryName : '', item.accountName].filter(Boolean).join('・')}
              </p>
              <p className="type-sub text-text2">{t('ui.recurring.found.why', { count: item.occurrences, date: day(item.lastDate) })}</p>
              {canWrite && (
                <div className="mt-2 flex flex-wrap gap-2">
                  <Button type="button" variant="secondary" size="sm" disabled={busy !== ''} aria-label={`${t('features.smartAssist.createRecurring')}：${name}`} onClick={() => onCreate(item)}>{t('features.smartAssist.createRecurring')}</Button>
                  <Button type="button" variant="ghost" size="sm" loading={busy === item.signature} aria-label={`${t('features.smartAssist.dismiss')}：${name}`} onClick={() => onDismiss(item)}>{t('features.smartAssist.dismiss')}</Button>
                </div>
              )}
            </li>
          );
        })}
      </ul>
    </Card>
  );
}
