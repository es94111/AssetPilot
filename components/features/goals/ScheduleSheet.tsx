'use client';

import { useRef } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Money } from '@/components/ui/Money';
import { Sheet } from '@/components/ui/Sheet';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { addMonthsClamped } from '@/lib/savingsGoal';
import { useHomeData } from '../home/useHomeData';
import { useDates } from '../plan/dates';
import { Facts, useLast } from '../plan/parts';
import type { Plan, PlanDetail } from './model';

/** 還款表。本金和利息寫在應繳金額下面，三欄在手機上也放得下。 */
export function ScheduleSheet({ plan, today, onClose }: { plan: Plan | null; today: string; onClose: () => void }) {
  const { t } = useT();
  const { day, month } = useDates(today);
  const shown = useLast(plan);
  const next = useRef<HTMLTableRowElement>(null);
  const { data, error, reload } = useHomeData<PlanDetail>(shown ? `/api/repayment-plans/${shown.id}` : null);
  if (!shown) return null;
  const payments = data?.schedule.payments ?? [], upcoming = shown.scheduleComplete ? 0 : shown.elapsedPeriods + 1;
  return (
    <Sheet open={plan !== null} onOpenChange={(open) => { if (!open) onClose(); }} title={t('ui.goals.plan.scheduleOf', { name: shown.name })} description={t('ui.goals.plan.note')}>
      {!data ? error ? <ErrorState error={error} onRetry={reload} className="px-0" /> : <Loading className="space-y-3">{[0, 1, 2, 3, 4].map((i) => <Skeleton key={i} className="h-12 w-full" />)}</Loading> : (
        <>
          <Facts
            items={[
              { label: t('ui.goals.plan.monthly'), value: <Money value={data.monthlyPayment} /> },
              { label: t('ui.goals.plan.interest'), value: <Money value={data.totalInterest} /> },
              { label: t('ui.goals.plan.total'), value: <Money value={data.totalPayment} /> },
              { label: t('ui.goals.plan.last'), value: day(data.finalDueDate) },
            ]}
          />
          {upcoming > 6 && upcoming <= payments.length && (
            <Button type="button" variant="outline" size="sm" className="mt-4" onClick={() => { next.current?.scrollIntoView({ block: 'center' }); next.current?.focus({ preventScroll: true }); }}>{t('ui.goals.plan.jump', { period: upcoming })}</Button>
          )}
          <table className="mt-4 w-full border-collapse tabular-nums">
            <caption className="sr-only">{t('ui.goals.plan.scheduleOf', { name: data.name })}</caption>
            <thead className="type-sub text-text2">
              <tr className="border-b border-line-strong">
                <th scope="col" className="py-2 pe-2 text-start font-medium">{t('ui.goals.plan.period')}</th>
                <th scope="col" className="px-2 py-2 text-end font-medium">{t('ui.goals.plan.payment')}</th>
                <th scope="col" className="py-2 ps-2 text-end font-medium">{t('ui.goals.plan.balance')}</th>
              </tr>
            </thead>
            <tbody>
              {payments.map((row) => {
                const now = row.period === upcoming;
                return (
                  <tr key={row.period} ref={now ? next : undefined} tabIndex={now ? -1 : undefined} aria-current={now || undefined} className={`border-b border-line align-top outline-none last:border-b-0 ${row.period < upcoming || !upcoming ? 'text-text2' : ''} ${now ? 'goal-now' : ''}`}>
                    <td className="py-2.5 pe-2"><span className="type-row block">{t('ui.goals.plan.nth', { period: row.period })}</span><span className="type-sub text-text2">{now ? t('ui.goals.plan.nextTag') : month(addMonthsClamped(data.startDate, row.period - 1))}</span></td>
                    <td className="px-2 py-2.5 text-end">
                      <Money value={row.payment} className="type-amount-row block" />
                      <span className="type-sub inline-flex flex-wrap justify-end gap-x-2 text-text2"><span className="whitespace-nowrap">{t('ui.goals.plan.principal')} <Money value={row.principal} /></span><span className="whitespace-nowrap">{t('ui.goals.plan.interestShort')} <Money value={row.interest} /></span></span>
                    </td>
                    <td className="py-2.5 ps-2 text-end"><Money value={row.remainingBalance} className="type-body" /></td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </>
      )}
    </Sheet>
  );
}
