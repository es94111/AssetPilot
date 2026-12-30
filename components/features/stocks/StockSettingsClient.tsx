'use client';

import { ChevronRight, Plus } from 'lucide-react';
import Link from 'next/link';
import { useMemo, useRef, useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, buttonVariants } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { Money } from '@/components/ui/Money';
import { Presence } from '@/components/ui/Presence';
import { Row } from '@/components/ui/Row';
import { getActiveLedgerId } from '@/lib/clientApi';
import { byNext, PLAN_KEYS, readPlan, upcomingCost, type Plan } from './plans/plan';
import { PlanForm } from './plans/PlanForm';
import { PlanList, usePlanSwitch } from './plans/PlanList';
import { useSchedule } from './plans/planText';
import { SETTINGS_HREF } from './settings/StockSettings';
import { DeleteDialog } from './shared/DeleteDialog';
import { InvestPage } from './shared/InvestPage';
import { ledgerApi } from './shared/ledgerApi';
import { checkedRemove } from './shared/removeRecord';
import { foreign } from './shared/records';
import styles from './shared/tabs.module.css';
import type { FormAccount } from './shared/useFormContext';
import { usePortfolio, useRows } from './shared/useRows';
import { useToday } from './shared/useToday';

type Doing = { kind: 'add' } | { kind: 'edit' | 'remove'; plan: Plan };

/** 定期定額。股票設定在持股頁的最下面，這裡留一個連結。 */
export default function StockSettingsClient() {
  const { t } = useT();
  const { canWrite, timezone } = useActiveLedger();
  const today = useToday(timezone);
  const recurring = useRows<Record<string, unknown>>('/api/stock-recurring'), portfolio = usePortfolio();
  // 帳戶名稱讀不到時，定期定額仍然看得到。
  const accounts = useRows<FormAccount>('/api/accounts');
  const [doing, setDoing] = useState<Doing | null>(null);
  const { switching, turn } = usePlanSwitch();
  const title = useRef<HTMLHeadingElement>(null);

  const stocks = portfolio.value?.stocks ?? [];
  const plans = useMemo(() => (recurring.value ?? []).map((row) => readPlan(row, portfolio.value?.stocks ?? [])), [recurring.value, portfolio.value]);
  // 剛暫停或恢復的，等清單重讀好才換位置。
  const active = plans.filter((plan) => plan.active).sort(byNext), paused = plans.filter((plan) => !plan.active);
  const coming = today ? upcomingCost(plans, today) : [];
  const list = {
    today, switching, accountName: (id: string) => accounts.value?.find((account) => account.id === id)?.name ?? '',
    onOpen: canWrite ? (plan: Plan) => setDoing({ kind: 'edit', plan }) : undefined, onTurn: canWrite ? (plan: Plan, on: boolean) => void turn(plan, on) : undefined,
  };
  const add = () => setDoing({ kind: 'add' });

  return (
    <InvestPage sources={[recurring, portfolio]} actions={canWrite && stocks.length > 0 ? <Button type="button" variant="outline" onClick={add}><Plus aria-hidden="true" strokeWidth={1.75} />{t('ui.invest.plan.add')}</Button> : undefined}>
      {() => (
        <>
          <section aria-labelledby="plans-title" className={styles.sections} data-testid="plans">
            <h2 id="plans-title" ref={title} tabIndex={-1} className="sr-only">{t('ui.invest.plan.title')}</h2>
            {!plans.length ? (
              <Card>
                <EmptyState
                  title={t(canWrite ? 'ui.invest.plan.empty' : 'ui.invest.plan.emptyViewer')} hint={canWrite ? t(stocks.length ? 'ui.invest.plan.emptyHint' : 'ui.invest.plan.emptyNoStock') : undefined}
                  action={canWrite && (stocks.length ? <Button type="button" onClick={add}>{t('ui.invest.plan.add')}</Button> : <Link href="/stocks/portfolio" className={buttonVariants({ variant: 'outline' })}>{t('ui.invest.div.toHoldings')}</Link>)}
                />
              </Card>
            ) : (
              <>
                <div data-testid="plans-coming">
                  <p className="type-body font-medium text-text2">{t('ui.invest.plan.coming')}</p>
                  {coming.length ? coming.map(({ currency, amount }) => <p key={currency} className={styles.hero}><Money value={amount} currency={foreign(currency)} symbol fit /></p>) : <p className="type-title">{t('ui.invest.plan.nothing')}</p>}
                </div>
                {active.length > 0 && <div><h3 className="type-section px-1 pb-2">{t('ui.invest.plan.active')}</h3><PlanList plans={active} {...list} /></div>}
                {paused.length > 0 && <div><h3 className="type-section px-1 pb-2">{t('ui.invest.plan.isPaused')}</h3><PlanList plans={paused} {...list} /><p className="type-sub px-1 pt-2 text-text2">{t('ui.invest.plan.pausedHint')}</p></div>}
              </>
            )}
            <Card padded={false}><Row title={t('ui.invest.set.title')} detail={t('ui.invest.set.where')} href={SETTINGS_HREF} trailing={<ChevronRight aria-hidden="true" className="size-4 shrink-0 text-text2" />} /></Card>
          </section>
          <Presence>{doing?.kind === 'add' && <PlanForm stocks={stocks} onClose={() => setDoing(null)} />}</Presence>
          <Presence>{doing?.kind === 'edit' && <PlanForm stocks={stocks} plan={doing.plan} onClose={() => setDoing(null)} onDelete={() => setDoing({ kind: 'remove', plan: doing.plan })} />}</Presence>
          <Presence>{doing?.kind === 'remove' && <RemovePlan plan={doing.plan} onClose={() => setDoing(null)} onDeleted={() => { setDoing(null); setTimeout(() => title.current?.focus(), 300); }} />}</Presence>
        </>
      )}
    </InvestPage>
  );
}

function RemovePlan({ plan, onClose, onDeleted }: { plan: Plan; onClose: () => void; onDeleted: () => void }) {
  const { t } = useT();
  const schedule = useSchedule();
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  return (
    <DeleteDialog
      title={t('ui.invest.plan.delete')} name={plan.name} detail={schedule(plan)} amount={<><span className="type-sub font-normal text-text2">{t('ui.invest.plan.each')}</span> <Money value={plan.amount} currency={foreign(plan.currency)} /></>}
      effects={[t('ui.invest.plan.deleteKeeps')]} done={t('ui.invest.plan.deleted', { name: plan.name })} onClose={onClose} onDeleted={onDeleted}
      run={() => checkedRemove({
        api: { ...api, list: async <T,>(url: string) => (await api.list<Record<string, unknown>>(url)).map((row) => readPlan(row, [])) as T[] },
        list: '/api/stock-recurring', url: `/api/stock-recurring/${plan.id}`, record: plan, keys: PLAN_KEYS, changed: t('ui.invest.del.changed'),
      })}
    />
  );
}
