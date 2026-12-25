'use client';

import type { CSSProperties } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Money } from '@/components/ui/Money';
import { Progress } from '@/components/ui/Progress';
import { headline, type Headline } from '@/lib/budgetPlan';
import { useSay } from '../home/format';
import { Facts } from '../plan/parts';
import type { BudgetView } from './useBudgetData';

/** 最上面的主數字：還能花多少。有總預算時和首頁是同一個數字。 */
export function Hero({ view, month, canWrite, onAdjust }: { view: BudgetView; month: number; canWrite: boolean; onAdjust: () => void }) {
  const { t } = useT();
  const say = useSay();
  const { home, sum, total } = view;
  const whole = home.budget !== null;
  // 沒有總預算時，用同一套規則算各分類的合計。
  const source = whole ? home : { ...home, expense: sum.used, daily: [sum.used], budget: sum };
  const main = headline(source) as Headline;
  const budget = source.budget!, spent = source.expense, future = !home.current && home.daysLeft > 0;
  const bad = main.kind === 'over' || main.kind === 'willOver' || main.kind === 'pastOver';

  const titles: Record<Headline['kind'], string> = {
    left: whole ? 'ui.route.monthLeft' : 'ui.budget.someLeft', over: 'ui.route.overTitle', willOver: future ? 'ui.budget.futureOver' : 'ui.route.willOverTitle',
    pastUnder: 'ui.budget.pastUnder', pastOver: 'ui.budget.pastOver', future: 'ui.budget.future',
  };
  const line = main.kind === 'left'
    ? main.amount === 0 ? t('ui.budget.exactLine', { days: home.daysLeft }) : main.perDay === null ? t('ui.route.daysLeft', { days: home.daysLeft }) : t('ui.route.perDay', { amount: say(main.perDay), days: home.daysLeft })
    : main.kind === 'over' ? t('ui.budget.overLine', { spent: say(spent), total: say(budget.total) })
      : main.kind === 'willOver' ? t('ui.budget.willOverLine', { amount: say(budget.fixedLeft) })
        : main.kind === 'future' ? budget.fixedLeft > 0 ? t('ui.budget.futureLine', { amount: say(budget.fixedLeft) }) : t('ui.budget.futurePlain')
          : t(whole ? 'ui.budget.pastLine' : 'ui.budget.pastLineSome', { spent: say(spent), total: say(budget.total) });
  const day = Number(home.today.slice(8, 10)), today = home.current ? day / home.daysInMonth : undefined;
  const label = t(whole ? 'ui.budget.totalName' : 'ui.budget.sumName');

  return (
    <Card aria-labelledby="budget-hero" data-budget-hero={main.kind} className="desktop:px-6 desktop:py-6">
      <div className="flex min-h-11 flex-wrap items-center justify-between gap-x-4">
        <h2 id="budget-hero" tabIndex={-1} className="type-section min-w-0 text-text2 outline-none">{t(titles[main.kind], { month })}</h2>
        {canWrite && (total || bad) && <Button type="button" variant={bad ? 'secondary' : 'outline'} size="sm" onClick={onAdjust}>{t('ui.budget.adjust')}</Button>}
      </div>
      <p className="type-hero-mobile desktop:type-hero"><Money fit value={main.amount} symbol /></p>
      <p className={`type-body mt-1 text-pretty ${bad ? 'font-medium text-warn' : 'text-text2'}`}>{line}</p>
      <div className="mt-5 [--progress-size:0.75rem]">
        <Progress
          label={label} value={spent} max={budget.total} kept={budget.fixedLeft} today={today} tone={bad ? 'warn' : 'text'}
          valueText={t('ui.budget.bar', { spent: say(spent), total: say(budget.total) })}
        />
        {today !== undefined && main.kind !== 'over' && (
          <p aria-hidden="true" className="type-tiny relative mt-1.5 h-4 text-text2">
            <span className="absolute -translate-x-1/2 whitespace-nowrap" style={{ insetInlineStart: `clamp(1em, ${today * 100}%, 100% - 1em)` } as CSSProperties}>{t('ui.core.today')}</span>
          </p>
        )}
      </div>
      <Facts
        className="mt-4 gap-x-2 [--fact:6.125rem]"
        items={[
          { label: t('ui.route.spent'), value: <Money value={spent} /> },
          ...(budget.fixedLeft > 0 ? [{ label: <span className="inline-flex items-center gap-1.5"><i aria-hidden="true" className="budget-stripe" />{t('ui.route.fixed')}</span>, value: <Money value={budget.fixedLeft} /> }] : []),
          { label: label, value: <Money value={budget.total} /> },
        ]}
      />
      {!whole && <p className="type-sub mt-3 text-text2">{t('ui.budget.someNote')}</p>}
    </Card>
  );
}
