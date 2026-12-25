'use client';

import { Plus } from 'lucide-react';
import { useT } from '@/components/i18n/I18nProvider';
import Link from 'next/link';
import { Card, CardHeader } from '@/components/ui/Card';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { Money } from '@/components/ui/Money';
import { Row } from '@/components/ui/Row';
import { perMonth } from '@/lib/recurringSchedule';
import { useSay } from '../home/format';
import { transactionsHref, monthRange } from '../home/links';
import { useDates } from '../plan/dates';
import { Notice } from '../plan/parts';
import type { Loose } from './model';
import type { BudgetView } from './useBudgetData';

const HEAD = 'px-4 pt-4 pb-1 tablet:px-5 tablet:pt-5 desktop:px-6';
const SHOWN = 4;

/** 固定支出吃掉多少預算，這個月還有哪幾筆沒扣。 */
/** 還在用、會算進預算的固定支出。一筆都沒有時，頁面不留右邊那一欄。 */
export const fixedExpenses = (view: BudgetView) => view.rules.filter((rule) => rule.type === 'expense' && !rule.excludeFromStats && rule.isActive);

export function FixedCard({ view, today, canWrite }: { view: BudgetView; today: string; canWrite: boolean }) {
  const { t } = useT();
  const say = useSay();
  const { soon, away } = useDates(today);
  const expenses = fixedExpenses(view);
  const stopped = expenses.filter((rule) => rule.needsAttention).length;
  const monthly = Math.round(expenses.filter((rule) => !rule.needsAttention).reduce((sum, rule) => sum + perMonth(rule.amount + Math.max(0, rule.fxFee || 0), rule.frequency), 0));
  const budget = view.home.budget?.total ?? 0;
  if (!expenses.length) return null;
  const rest = view.ahead.length - SHOWN;
  return (
    <Card padded={false} aria-labelledby="budget-fixed" data-budget-fixed="">
      <CardHeader id="budget-fixed" title={t('ui.budget.fixed.title')} link={{ href: '/finance/recurring', label: t('ui.shell.tabs.recurring') }} className={HEAD} />
      <p className="type-body px-4 pb-2 text-text2 tablet:px-5 desktop:px-6">
        {budget > 0 && monthly > budget ? t('ui.budget.fixed.over', { amount: say(monthly), over: say(monthly - budget) }) : budget > 0 ? t('ui.budget.fixed.share', { amount: say(monthly), percent: Math.round(monthly / budget * 100) }) : t('ui.budget.fixed.monthly', { amount: say(monthly) })}
      </p>
      {stopped > 0 && (
        <Notice className="mx-4 mb-2 tablet:mx-5 desktop:mx-6" action={canWrite ? <Link href="/finance/recurring" className="type-body inline-flex min-h-11 items-center font-semibold text-accent-text hover:underline hover:underline-offset-4">{t('ui.home.todo.fix')}</Link> : undefined}>
          {t('ui.budget.fixed.stopped', { count: stopped })}
        </Notice>
      )}
      {view.ahead.length > 0 ? (
        <ul className="plan-rows">
          {view.ahead.slice(0, SHOWN).map((item) => (
            <li key={`${item.id}${item.date}`}><Row title={item.title} detail={`${away(item.date)}・${soon(item.date)}`} amount={<Money value={item.amount} kind="expense" />} /></li>
          ))}
          {rest > 0 && <li className="type-sub px-4 pt-1 pb-3 text-text2 tablet:px-5 desktop:px-6">{t('ui.budget.fixed.more', { count: rest, amount: say(view.ahead.slice(SHOWN).reduce((sum, item) => sum + item.amount, 0)) })}</li>}
        </ul>
      ) : <p className="type-body px-4 pb-4 tablet:px-5 tablet:pb-5 desktop:px-6">{t('ui.budget.fixed.allPaid')}</p>}
    </Card>
  );
}

/** 有花錢、沒有設預算的分類。按一下就能設。 */
export function LooseCard({ items, yearMonth, onPick }: { items: readonly Loose[]; yearMonth: string; onPick?: (item: Loose) => void }) {
  const { t } = useT();
  const say = useSay();
  if (!items.length) return null;
  return (
    <Card padded={false} aria-labelledby="budget-loose" data-budget-loose="">
      <CardHeader id="budget-loose" title={t('ui.budget.loose.title')} className={HEAD} />
      <p className="type-body px-4 pb-2 text-text2 tablet:px-5 desktop:px-6">{t(onPick ? 'ui.budget.loose.hint' : 'ui.budget.loose.sum', { count: items.length, amount: say(items.reduce((sum, item) => sum + item.amount, 0)) })}</p>
      <ul className="plan-rows">
        {items.map((item) => {
          const act = item.categoryId && onPick ? { onClick: () => onPick(item) } : { href: transactionsHref(monthRange(yearMonth), 'expense', item.categoryId) };
          return (
            <li key={item.categoryId ?? ''}>
              <Row
                {...act} icon={<CategoryIcon name={item.name} color={item.color} />} title={item.name || t('ui.home.uncategorized')}
                detail={item.partly ? t('ui.budget.loose.partly') : item.categoryId ? undefined : t('ui.budget.loose.none')} amount={<Money value={item.amount} />}
                trailing={item.categoryId && onPick ? <Plus aria-hidden="true" strokeWidth={1.75} className="size-5 shrink-0 text-accent-text" /> : undefined}
              />
            </li>
          );
        })}
      </ul>
    </Card>
  );
}
