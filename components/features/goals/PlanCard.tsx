'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Money } from '@/components/ui/Money';
import { Progress } from '@/components/ui/Progress';
import { useSay } from '../home/format';
import { useDates } from '../plan/dates';
import { Facts, Notice } from '../plan/parts';
import type { Plan } from './model';

/** 一筆貸款：什麼時候還清、剩多少、下次繳多少。數字都是照時程推算的，沒有記錄實際還款。 */
export function PlanCard({ plan, today, canWrite, onEdit, onSchedule }: { plan: Plan; today: string; canWrite: boolean; onEdit: () => void; onSchedule: () => void }) {
  const { t } = useT();
  const say = useSay();
  const { soon, month, away } = useDates(today);
  const elapsed = t('ui.goals.plan.elapsed', { elapsed: plan.elapsedPeriods, total: plan.periods });
  return (
    <Card aria-labelledby={`plan-${plan.id}`} data-plan={!plan.scheduleValid ? 'invalid' : plan.scheduleComplete ? 'complete' : 'open'} className="desktop:p-6">
      <h3 id={`plan-${plan.id}`} className="type-section [overflow-wrap:anywhere]">{plan.name}</h3>
      <p className="type-sub mt-0.5 text-text2">{t('ui.goals.plan.terms', { principal: say(plan.principal), rate: plan.annualRatePercent, periods: plan.periods })}</p>
      {!plan.scheduleValid ? <Notice className="mt-4">{t(canWrite ? 'ui.goals.plan.invalid' : 'ui.goals.plan.invalidViewer')}</Notice> : (
        <>
          <p className="mt-4 flex flex-wrap items-baseline justify-between gap-x-4">
            <span><span className="type-sub me-2 text-text2">{t('ui.goals.plan.balance')}</span><Money value={plan.remainingBalance} className="type-amount-mid" /></span>
            <span className="type-body font-medium">{t(plan.scheduleComplete ? 'ui.goals.plan.done' : 'ui.goals.plan.finish', { month: month(plan.finalDueDate) })}</span>
          </p>
          <Progress className="mt-2.5" kind="goal" label={t('ui.goals.plan.progress', { name: plan.name })} value={plan.progressPercent} max={100} valueText={elapsed}><span>{elapsed}</span></Progress>
          <Facts
            className="mt-4"
            items={[
              ...(plan.nextDueDate && !plan.scheduleComplete ? [{ label: t('ui.goals.plan.next'), value: <Money value={plan.nextPaymentAmount} />, note: <><span className="whitespace-nowrap">{away(plan.nextDueDate)}</span>・<span className="whitespace-nowrap">{soon(plan.nextDueDate)}</span></> }] : []),
              { label: t('ui.goals.plan.interest'), value: <Money value={plan.totalInterest} />, note: plan.scheduleComplete ? undefined : t('ui.goals.plan.interestLeft', { amount: say(plan.remainingInterest) }) },
            ]}
          />
        </>
      )}
      <div className="mt-4 flex flex-wrap gap-2">
        {plan.scheduleValid && <Button type="button" variant="outline" size="sm" aria-label={`${t('ui.goals.plan.schedule')}：${plan.name}`} onClick={onSchedule}>{t('ui.goals.plan.schedule')}</Button>}
        {canWrite && <Button type="button" variant="ghost" size="sm" aria-label={`${t('ui.plan.edit')}：${plan.name}`} onClick={onEdit}>{t('ui.plan.edit')}</Button>}
      </div>
    </Card>
  );
}
