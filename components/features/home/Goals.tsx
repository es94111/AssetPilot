'use client';

import Link from 'next/link';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { buttonVariants } from '@/components/ui/button';
import { EmptyState } from '@/components/ui/EmptyState';
import { Progress } from '@/components/ui/Progress';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import type { HomeGoal } from '@/types/api';
import { shortDate, useSay } from './format';
import { ModuleCard, ModuleError } from './ModuleShell';
import { useHomeData } from './useHomeData';

const SHOWN = 3;
/** 過期和落後的排前面，完成的排最後。 */
const urgency = (goal: HomeGoal) => (goal.achieved ? 3 : goal.overdue ? 0 : goal.behind ? 1 : 2);

/** 存錢目標：進度、還差多少、剩幾天。 */
export function Goals() {
  const { t } = useT();
  const say = useSay();
  const { canWrite } = useActiveLedger();
  const { data, error, reload } = useHomeData<HomeGoal[]>('/api/goals');
  const goals = [...(data ?? [])].sort((a, b) => urgency(a) - urgency(b) || a.targetDate.localeCompare(b.targetDate));
  const status = (goal: HomeGoal) => goal.achieved ? t('ui.home.goals.done')
    : goal.overdue ? t('ui.home.goals.overdue', { date: `${goal.targetDate.slice(0, 4)}/${shortDate(goal.targetDate)}` })
      : goal.behind ? t('ui.home.goals.behind', { amount: say(goal.shortfallAmount) }) : t('ui.home.goals.days', { days: goal.daysRemaining });
  return (
    <ModuleCard id="goals" title={t('ui.home.goals.title')} link={{ href: '/finance/goals', label: t('ui.home.goals.link') }}>
      {!data ? (error ? <ModuleError error={error} onRetry={reload} /> : (
        <Loading>{[0, 1].map((i) => <div key={i} className="py-2"><Skeleton className="h-6 w-28" /><Skeleton className="mt-2 h-2.5 w-full" /><Skeleton className="mt-2 h-[1.125rem] w-36" /></div>)}</Loading>
      )) : !goals.length ? (
        <EmptyState compact title={t('ui.home.goals.empty')} action={canWrite ? <Link href="/finance/goals" className={buttonVariants({ variant: 'outline' })}>{t('ui.home.goals.add')}</Link> : undefined} />
      ) : (
        <ul className="space-y-4">
          {goals.slice(0, SHOWN).map((goal) => (
            <li key={goal.id}>
              <p className="type-row mb-2 flex items-baseline justify-between gap-3"><span className="min-w-0 [overflow-wrap:anywhere]">{goal.name}</span><span className="type-amount-row tabular-nums">{Math.floor(goal.progressPercent)}%</span></p>
              <Progress kind="goal" label={goal.name} value={goal.contributedAmount} max={goal.targetAmount}>
                <span>{goal.achieved ? '' : t('ui.home.goals.left', { amount: say(goal.remainingAmount) })}</span>
                <span className={goal.overdue || (goal.behind && !goal.achieved) ? 'font-medium text-warn' : undefined}>{status(goal)}</span>
              </Progress>
            </li>
          ))}
          {goals.length > SHOWN && <li className="type-sub text-text2">{t('ui.home.goals.more', { count: goals.length - SHOWN })}</li>}
        </ul>
      )}
    </ModuleCard>
  );
}
