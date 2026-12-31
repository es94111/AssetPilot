'use client';

import { Plus } from 'lucide-react';
import { useRouter, useSearchParams } from 'next/navigation';
import { useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import PageHeader from '@/components/layout/PageHeader';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Card, CardHeader } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { Money } from '@/components/ui/Money';
import { Loading, Skeleton, SkeletonRows } from '@/components/ui/Skeleton';
import { getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { shiftMonth } from '@/lib/budgetPlan';
import { useSlide } from '@/lib/motion';
import { removeEdit } from '@/lib/saveEdit';
import { ledgerApi } from '@/lib/saveOnce';
import { useSay } from '../home/format';
import { Stale } from '../home/Notices';
import { useHomeData } from '../home/useHomeData';
import { useToday } from '../plan/dates';
import { DeleteDialog, Notice, type Deletion } from '../plan/parts';
import '../plan/plan.css';
import './budget.css';
import { BudgetSheet, type Target } from './BudgetSheet';
import { Hero } from './Hero';
import { phaseOf, type Budget, type Row } from './model';
import { Rows } from './Rows';
import { SetupSheet, type Method } from './SetupSheet';
import { FixedCard, fixedExpenses, LooseCard } from './Side';
import { useBudgetData, type BudgetView } from './useBudgetData';

const MONTH = /^\d{4}-(0[1-9]|1[0-2])$/;
const PATH = '/finance/budget';

interface Setup { key: number; yearMonth: string; today: string; view: BudgetView; start?: Method }

export default function BudgetClient() {
  const { t } = useT();
  const say = useSay();
  const router = useRouter();
  const { activeId, timezone, canWrite } = useActiveLedger();
  const today = useToday(timezone);
  const picked = useSearchParams().get('month') ?? '';
  const current = today.slice(0, 7), last = today && shiftMonth(current, 12);
  // 沒有選月份時跟著帳本時區的本月走。過了午夜會自己換，已經打開的面板不受影響。
  const month = MONTH.test(picked) && (!last || picked <= last) ? picked : current;
  const { view, error, at, reload } = useBudgetData(month, today);
  const before = useHomeData<Budget[]>(view && !view.budgets.length && canWrite ? `/api/budgets?yearMonth=${shiftMonth(month, -1)}` : null);

  const [target, setTarget] = useState<Target | null>(null);
  const [setup, setSetup] = useState<Setup | null>(null);
  const [setupOpen, setSetupOpen] = useState(false);
  const [deletion, setDeletion] = useState<Deletion | null>(null);

  const number = Number(month.slice(5, 7)), beforeNumber = month ? Number(shiftMonth(month, -1).slice(5, 7)) : 0;
  const goTo = (value: string) => router.push(value === current ? PATH : `${PATH}?month=${value}`, { scroll: false });
  const openSetup = (start?: Method) => { if (view) { setSetup((now) => ({ key: (now?.key ?? 0) + 1, yearMonth: month, today, view, start })); setSetupOpen(true); } };
  const openRow = (row: Row) => setTarget({ yearMonth: month, categoryId: row.budget.categoryId, amount: row.amount, row });
  const openTotal = () => setTarget({ yearMonth: month, categoryId: null, amount: Number(view?.total?.amount) || 0, spent: view?.home.expense });

  const askDelete = (item: Target) => {
    const budget = view?.budgets.find((other) => (other.categoryId ?? null) === item.categoryId);
    if (!budget) return;
    const api = ledgerApi(getActiveLedgerId());
    const name = item.categoryId ? item.row?.name || t('ui.budget.goneCategory') : t('ui.budget.totalName');
    const deletionOf = (base: Budget): Deletion => ({
      title: t('ui.budget.delete.title'), name, detail: t('ui.budget.monthOf', { month: Number(item.yearMonth.slice(5, 7)) }), amount: <Money value={base.amount} />,
      effects: [t('ui.budget.delete.keep'), t(item.categoryId ? 'ui.budget.delete.category' : 'ui.budget.delete.total')],
      remove: () => removeEdit({ api, url: '/api/budgets', list: `/api/budgets?yearMonth=${item.yearMonth}`, base, contents: (row) => [Number(row.amount)] }), renew: deletionOf,
      done: t('ui.budget.delete.done', { name }), onDeleted: () => notifyDataChanged('budgets'), focusAfter: 'budget-list-title',
    });
    setTarget(null);
    setDeletion(deletionOf(budget));
  };

  const phase = month && today ? phaseOf(month, today) : 'current';
  const total = Number(view?.total?.amount) || 0, over = view && total ? view.sum.total - total : 0;
  const empty = view !== null && !view.budgets.length;
  const grid = useSlide<HTMLDivElement>(view ? month : '');
  const fixed = view && phase !== 'past' && fixedExpenses(view).length > 0 ? <FixedCard view={view} today={today} canWrite={canWrite} /> : null;
  const copyable = (before.data?.length ?? 0) > 0;
  const add = canWrite && (
    <Button type="button" variant="ghost" size="sm" className="-my-1 -me-3 text-accent-text" onClick={() => setTarget({ yearMonth: month, categoryId: undefined, amount: 0 })}>
      <Plus aria-hidden="true" />{t('ui.budget.addCategory')}
    </Button>
  );

  return (
    <div>
      <PageHeader
        title={t('ui.shell.nav.planning')} month={{ value: month, onChange: goTo, current: current || undefined, max: last || undefined }}
      />
      {!view ? error ? <LoadErrorState error={error} onRetry={reload} /> : <BudgetSkeleton /> : (
        <div ref={grid} className="plan-grid" data-columns={(fixed || view.loose.length) ? 2 : 1} data-budget={month}>
          <div className="plan-stack">
            {!!error && <Stale error={error} at={at} timezone={timezone} onRetry={reload} />}
            {empty ? (
              <Card>
                <EmptyState
                  character="bento" title={t(phase === 'past' ? 'ui.budget.empty.past' : 'ui.budget.empty.title', { month: number })} hint={canWrite ? t('ui.budget.empty.hint') : undefined}
                  action={canWrite && (
                    <>
                      <Button type="button" onClick={() => openSetup()}>{t('ui.budget.setup.open')}</Button>
                      {copyable && <Button type="button" variant="outline" onClick={() => openSetup('copy')}>{t('ui.budget.empty.copy', { month: beforeNumber })}</Button>}
                    </>
                  )}
                />
              </Card>
            ) : <Hero view={view} month={number} canWrite={canWrite} onAdjust={view.total ? openTotal : () => openSetup('own')} />}
            {!empty && (
              <Card padded={false} aria-labelledby="budget-list-title">
                <CardHeader id="budget-list-title" title={t('ui.budget.listTitle')} action={add || undefined} className="px-4 pt-4 pb-1 tablet:px-5 tablet:pt-5 desktop:px-6" />
                {over > 0 && <Notice className="mx-4 my-2 tablet:mx-5 desktop:mx-6">{t('ui.budget.sumOver', { sum: say(view.sum.total), over: say(over) })}</Notice>}
                {view.rows.length ? <Rows rows={view.rows} phase={phase} onOpen={openRow} /> : <EmptyState compact title={t('ui.budget.noRows')} hint={canWrite ? t('ui.budget.noRowsHint') : undefined} />}
              </Card>
            )}
            {!empty && canWrite && <Button type="button" variant="outline" className="justify-self-center" onClick={() => openSetup()}>{t('ui.budget.setup.again', { month: number })}</Button>}
          </div>
          {(fixed || view.loose.length > 0) && (
            <div className="plan-stack">
              {fixed}
              <LooseCard items={view.loose} yearMonth={month} onPick={canWrite ? (item) => setTarget({ yearMonth: month, categoryId: item.categoryId, amount: 0, spent: item.amount }) : undefined} />
            </div>
          )}
        </div>
      )}
      {view && activeId && (
        <BudgetSheet
          target={target} today={today} phase={phase} categories={view.categories} taken={new Set(view.budgets.map((budget) => budget.categoryId ?? ''))} canWrite={canWrite}
          onClose={() => setTarget(null)} onDelete={askDelete}
        />
      )}
      {setup && <SetupSheet key={setup.key} yearMonth={setup.yearMonth} today={setup.today} budgets={setup.view.budgets} categories={setup.view.categories} rules={setup.view.rules} start={setup.start} open={setupOpen} onClose={() => setSetupOpen(false)} />}
      <DeleteDialog item={deletion} onClose={() => setDeletion(null)} />
    </div>
  );
}

/** 和真正的內容一樣大，載完不會跳。 */
export function BudgetSkeleton() {
  return (
    <div className="plan-grid" data-columns="2">
      <div className="plan-stack">
        <Card className="desktop:px-6 desktop:py-6">
          <Loading><Skeleton className="h-6 w-24" /><Skeleton className="mt-2 h-14 w-56" /><Skeleton className="mt-3 h-5 w-48" /><Skeleton className="mt-6 h-3 w-full" /><Skeleton className="mt-9 h-11 w-full" /></Loading>
        </Card>
        <Card padded={false} className="py-4"><SkeletonRows count={5} /></Card>
      </div>
      <div className="plan-stack"><Card padded={false} className="py-4"><SkeletonRows count={4} /></Card></div>
    </div>
  );
}
