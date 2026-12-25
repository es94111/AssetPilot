'use client';

import { Plus } from 'lucide-react';
import Link from 'next/link';
import { useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import PageHeader from '@/components/layout/PageHeader';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { Money } from '@/components/ui/Money';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { isLagging } from '@/lib/goalPlan';
import { removeEdit } from '@/lib/saveEdit';
import { ledgerApi, type LedgerApi } from '@/lib/saveOnce';
import { Stale } from '../home/Notices';
import { useHomeData } from '../home/useHomeData';
import { useToday } from '../plan/dates';
import { DeleteDialog, type Deletion } from '../plan/parts';
import { GoalCard } from './GoalCard';
import { GoalForm } from './GoalForm';
import './goals.css';
import { goalContents, planContents, type Goal, type Option, type Plan } from './model';
import { PlanCard } from './PlanCard';
import { PlanForm } from './PlanForm';
import { ScheduleSheet } from './ScheduleSheet';
import { TrialSheet } from './TrialSheet';

type Panel = { kind: 'goal'; item: Goal | null } | { kind: 'plan'; item: Plan | null } | { kind: 'trial'; goal: string };

export default function GoalsClient() {
  const { t } = useT();
  const { timezone, canWrite } = useActiveLedger();
  const today = useToday(timezone);
  const goals = useHomeData<Goal[]>('/api/goals'), plans = useHomeData<Plan[]>('/api/repayment-plans');
  // 名稱和選單用的，讀不到時目標照樣看得到。
  const accounts = useHomeData<Option[]>('/api/accounts'), categories = useHomeData<Option[]>('/api/categories');

  const [panel, setPanel] = useState<{ key: number; open: boolean; content: Panel } | null>(null);
  const [schedule, setSchedule] = useState<Plan | null>(null);
  const [deletion, setDeletion] = useState<Deletion | null>(null);
  const show = (content: Panel) => setPanel((now) => ({ key: (now?.key ?? 0) + 1, open: true, content }));
  const close = () => setPanel((now) => (now ? { ...now, open: false } : now));

  const error = goals.error || plans.error;
  const reload = () => { for (const part of [goals, plans, accounts, categories]) part.reload(); };
  const spending = (categories.data ?? []).filter((category) => category.type === 'expense');
  const ordered = spending.filter((category) => !category.parentId).flatMap((top) => [top, ...spending.filter((category) => category.parentId === top.id)]);

  const nameIn = (list: Option[] | null, id: string, gone: string) => (list ? list.find((item) => item.id === id)?.name ?? t(gone) : '…');
  const source = (goal: Goal) => goal.accountId ? t('ui.goals.fromAccount', { name: nameIn(accounts.data, goal.accountId, 'ui.goals.goneAccount') })
    : goal.categoryId ? t('ui.goals.fromCategory', { name: nameIn(categories.data, goal.categoryId, 'ui.budget.goneCategory') }) : t('ui.goals.fromNone');
  // 需要處理的在前，存到的在後，其他照日期。
  const rank = (goal: Goal) => (goal.achieved ? 3 : goal.overdue ? 0 : isLagging(goal, today) ? 1 : 2);
  const list = [...(goals.data ?? [])].sort((a, b) => rank(a) - rank(b) || a.targetDate.localeCompare(b.targetDate));
  const open = list.filter((goal) => !goal.achieved);

  const goalDeletion = (goal: Goal, api: LedgerApi): Deletion => ({
    title: t('ui.goals.delete.goal'), name: goal.name, detail: source(goal), amount: <Money value={goal.targetAmount} />, effects: [t('ui.goals.delete.goalKeep')],
    remove: () => removeEdit({ api, url: '/api/goals', base: goal, contents: goalContents }), renew: (latest) => goalDeletion(latest, api), done: t('ui.goals.delete.done', { name: goal.name }), onDeleted: () => notifyDataChanged('goals'), focusAfter: 'goals-title',
  });
  const planDeletion = (plan: Plan, api: LedgerApi): Deletion => ({
    title: t('ui.goals.delete.plan'), name: plan.name, detail: t('ui.goals.plan.elapsed', { elapsed: plan.elapsedPeriods, total: plan.periods }), amount: <Money value={plan.principal} />, effects: [t('ui.goals.delete.planKeep')],
    remove: () => removeEdit({ api, url: '/api/repayment-plans', base: plan, contents: planContents }), renew: (latest) => planDeletion(latest, api), done: t('ui.goals.delete.done', { name: plan.name }), onDeleted: () => notifyDataChanged('repayment-plans'), focusAfter: 'plans-title',
  });
  const askDelete = (item: Deletion) => { close(); setDeletion(item); };
  const deleteGoal = (goal: Goal) => askDelete(goalDeletion(goal, ledgerApi(getActiveLedgerId())));
  const deletePlan = (plan: Plan) => askDelete(planDeletion(plan, ledgerApi(getActiveLedgerId())));

  const add = (label: string, onClick: () => void) => <Button type="button" variant="outline" size="sm" onClick={onClick}><Plus aria-hidden="true" />{label}</Button>;
  const ready = goals.data && plans.data && today;
  return (
    <div>
      <PageHeader title={t('ui.shell.nav.planning')} />
      {!ready ? error ? <LoadErrorState error={error} onRetry={reload} /> : <GoalsSkeleton /> : (
        <>
          {!!error && <div className="mb-4"><Stale error={error} at={Math.min(goals.at, plans.at)} timezone={timezone} onRetry={reload} /></div>}
          <div className="goals-grid" data-goals="">
            <section aria-labelledby="goals-title" className="goals-section">
              <div className="flex min-h-11 flex-wrap items-center gap-2">
                <h2 id="goals-title" tabIndex={-1} className="type-title min-w-0 grow outline-none">{t('ui.goals.title')}</h2>
                <Button type="button" variant="ghost" size="sm" onClick={() => show({ kind: 'trial', goal: open[0]?.id ?? '' })}>{t('ui.goals.trial.title')}</Button>
                {canWrite && list.length > 0 && add(t('ui.goals.add'), () => show({ kind: 'goal', item: null }))}
              </div>
              {list.length ? (
                <ul className="goals-section">
                  {list.map((goal) => <li key={goal.id}><GoalCard goal={goal} source={source(goal)} today={today} canWrite={canWrite} onEdit={() => show({ kind: 'goal', item: goal })} onTry={() => show({ kind: 'trial', goal: goal.id })} /></li>)}
                </ul>
              ) : (
                <Card><EmptyState character="pilot" title={t('ui.goals.empty')} hint={canWrite ? t('ui.goals.emptyHint') : undefined} action={canWrite ? <Button type="button" onClick={() => show({ kind: 'goal', item: null })}>{t('ui.goals.add')}</Button> : undefined} /></Card>
              )}
            </section>
            <section aria-labelledby="plans-title" className="goals-section">
              <div className="flex min-h-11 flex-wrap items-center gap-2">
                <h2 id="plans-title" tabIndex={-1} className="type-title min-w-0 grow outline-none">{t('ui.goals.plan.title')}</h2>
                {canWrite && plans.data!.length > 0 && add(t('ui.goals.plan.add'), () => show({ kind: 'plan', item: null }))}
              </div>
              {plans.data!.length ? (
                <>
                  <ul className="goals-section">
                    {plans.data!.map((plan) => <li key={plan.id}><PlanCard plan={plan} today={today} canWrite={canWrite} onEdit={() => show({ kind: 'plan', item: plan })} onSchedule={() => setSchedule(plan)} /></li>)}
                  </ul>
                  <p className="type-sub text-text2">
                    {t('ui.goals.plan.note')}{canWrite && <> <Link href="/finance/recurring" className="-my-2 inline-flex min-h-11 items-center font-medium text-accent-text underline-offset-4 hover:underline">{t('ui.goals.plan.auto')}</Link></>}
                  </p>
                </>
              ) : (
                <Card><EmptyState title={t('ui.goals.plan.empty')} hint={canWrite ? t('ui.goals.plan.emptyHint') : undefined} action={canWrite ? <Button type="button" variant={list.length ? 'default' : 'outline'} onClick={() => show({ kind: 'plan', item: null })}>{t('ui.goals.plan.add')}</Button> : undefined} /></Card>
              )}
            </section>
          </div>
        </>
      )}
      {panel?.content.kind === 'goal' && <GoalForm key={panel.key} open={panel.open} goal={panel.content.item} today={today} accounts={accounts.data} categories={categories.data && ordered} listFailed={Boolean(accounts.error || categories.error)} onRetry={() => { accounts.reload(); categories.reload(); }} onClose={close} onDelete={deleteGoal} />}
      {panel?.content.kind === 'plan' && <PlanForm key={panel.key} open={panel.open} plan={panel.content.item} today={today} onClose={close} onDelete={deletePlan} />}
      {panel?.content.kind === 'trial' && <TrialSheet key={panel.key} open={panel.open} goals={open} start={panel.content.goal} today={today} onClose={close} />}
      <ScheduleSheet plan={schedule} today={today} onClose={() => setSchedule(null)} />
      <DeleteDialog item={deletion} onClose={() => setDeletion(null)} />
    </div>
  );
}

function GoalsSkeleton() {
  return (
    <Loading className="goals-grid">
      {[0, 1].map((column) => (
        <div key={column} className="goals-section">
          <div className="flex h-11 items-center"><Skeleton className="h-6 w-28" /></div>
          <Card className="desktop:p-6"><Skeleton className="h-6 w-32" /><Skeleton className="mt-2 h-4 w-48" /><Skeleton className="mt-4 h-2.5 w-full" /><Skeleton className="mt-5 h-16 w-full" /><Skeleton className="mt-5 h-11 w-40" /></Card>
        </div>
      ))}
    </Loading>
  );
}
