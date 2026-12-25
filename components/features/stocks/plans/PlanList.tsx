'use client';

import { TriangleAlert } from 'lucide-react';
import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Card } from '@/components/ui/Card';
import { Money } from '@/components/ui/Money';
import { Switch } from '@/components/ui/Switch';
import { useToast } from '@/components/ui/Toast';
import { getActiveLedgerId, isNetworkError, notifyDataChanged } from '@/lib/clientApi';
import { cn } from '@/lib/utils';
import { ledgerApi } from '../shared/ledgerApi';
import { shortDay } from '../shared/Months';
import { foreign } from '../shared/records';
import { isRefused } from '../shared/saveOnce';
import { nextPlanDate, readPlan, type Plan } from './plan';
import { useDayText, useSchedule } from './planText';

/** 暫停或恢復。伺服器只有「切換」，所以先看現在是哪一種；沒收到回應時再讀一次，照帳上真正的樣子說。 */
export function usePlanSwitch() {
  const { t } = useT();
  const show = useToast();
  const [switching, setSwitching] = useState<Readonly<Record<string, boolean>>>({});
  async function turn(plan: Plan, active: boolean) {
    if (plan.id in switching) return;
    setSwitching((old) => ({ ...old, [plan.id]: active }));
    const api = ledgerApi(getActiveLedgerId());
    const now = async () => (await api.list<Record<string, unknown>>('/api/stock-recurring')).map((row) => readPlan(row, [])).find(({ id }) => id === plan.id);
    let problem: unknown;
    try {
      const before = await now();
      if (!before) throw new Error('gone');
      if (before.active !== active) await api.patch(`/api/stock-recurring/${plan.id}/toggle`);
    } catch (error) {
      problem = error;
    }
    const after = await now().catch(() => undefined);
    if (after?.active === active) show(t(active ? 'ui.invest.plan.resumed' : 'ui.invest.plan.paused', { name: plan.name }), 'success');
    else if (isRefused(problem)) show((problem as { status?: number }).status === 403 ? t('ui.invest.save.forbidden') : (problem as Error).message, 'error');
    else if (after) show(t('ui.invest.plan.notSwitched'), 'error');
    else show(t(isNetworkError(problem) && navigator.onLine === false ? 'ui.invest.plan.switchOffline' : 'ui.invest.plan.switchUnsure'), 'error');
    notifyDataChanged('stocks');
    // 等清單重讀好才放開，開關不會先跳回去又跳回來。沒有改成的馬上放開。
    setTimeout(() => setSwitching(({ [plan.id]: _, ...rest }) => rest), after?.active === active ? 1500 : 0);
  }
  return { switching, turn };
}

export function PlanList({ plans, today, accountName, switching, onOpen, onTurn }: {
  plans: readonly Plan[]; today: string; accountName: (id: string) => string; switching: Readonly<Record<string, boolean>>;
  /** 檢視者沒有。 */
  onOpen?: (plan: Plan) => void; onTurn?: (plan: Plan, active: boolean) => void;
}) {
  const { t } = useT();
  const dayText = useDayText(today), schedule = useSchedule();
  return (
    <Card padded={false}>
      <ul className="divide-y divide-line">
        {plans.map((plan) => {
          const active = switching[plan.id] ?? plan.active, next = nextPlanDate(plan);
          const body = (
            <>
              <span className="type-row block font-semibold [overflow-wrap:anywhere]">{plan.name}{plan.name !== plan.symbol && <span className="type-sub ms-1.5 font-normal text-text2 tabular-nums">{plan.symbol}</span>}</span>
              <span className="type-body block font-medium">{schedule(plan)}・{t('ui.invest.plan.each')} <Money value={plan.amount} currency={foreign(plan.currency)} /></span>
              <span className="type-sub block text-text2">
                {[active ? next && (next < today ? t('ui.invest.plan.nextSoon') : t('ui.invest.plan.nextOn', { date: dayText(next) })) : t('ui.invest.plan.isPaused'), accountName(plan.accountId), plan.lastBought && t('ui.invest.plan.lastBought', { date: shortDay(plan.lastBought, today) })].filter(Boolean).join('・')}
              </span>
            </>
          );
          const box = cn('min-w-0 flex-1 px-4 py-3 text-start tablet:px-5', !active && 'text-text2');
          return (
            <li key={plan.id} data-plan={plan.symbol} className="flex flex-wrap items-center justify-end">
              {onOpen ? <button type="button" onClick={() => onOpen(plan)} className={cn(box, 'basis-52 cursor-pointer transition-colors duration-[var(--m-press)] hover:bg-surface2/60 focus-visible:-outline-offset-2')}>{body}</button> : <div className={cn(box, 'basis-52')}>{body}</div>}
              {onTurn && <Switch label={<span className="sr-only">{t('ui.invest.plan.switch', { name: plan.name })}</span>} checked={active} disabled={plan.id in switching} onChange={(on) => onTurn(plan, on)} className="px-4 tablet:pe-5" />}
              {active && plan.stop && (
                <p className="type-sub mx-4 mb-3 flex grow basis-full gap-2 rounded-control bg-warn-soft px-3 py-2 text-text forced-colors:border tablet:mx-5">
                  <TriangleAlert aria-hidden="true" strokeWidth={1.75} className="size-4 shrink-0 translate-y-0.5 text-warn" />
                  <span className="min-w-0">{t(`features.stocks.settings.stopReasons.${plan.stop.reason}`, { date: plan.stop.since ? shortDay(plan.stop.since, today) : '' })}</span>
                </p>
              )}
            </li>
          );
        })}
      </ul>
    </Card>
  );
}
