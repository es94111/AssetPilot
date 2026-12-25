'use client';

import { Plus } from 'lucide-react';
import { useCallback, useMemo, useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import PageHeader from '@/components/layout/PageHeader';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { Money } from '@/components/ui/Money';
import { Loading, Skeleton, SkeletonRows } from '@/components/ui/Skeleton';
import { useToast } from '@/components/ui/Toast';
import { addCalendarDays } from '@/lib/calendarDates';
import { getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { removeEdit } from '@/lib/saveEdit';
import { ledgerApi, Refused, UnclearReply, type LedgerApi } from '@/lib/saveOnce';
import type { HomeData } from '@/types/api';
import { Stale } from '../home/Notices';
import { useHomeData } from '../home/useHomeData';
import { useToday } from '../plan/dates';
import { DeleteDialog, Failure, focusIfLost, type Deletion } from '../plan/parts';
import '../plan/plan.css';
import { useSubmit } from '../plan/useSubmit';
import { useIsDesktop } from '../transactions/list/urlState';
import { RuleList, TroubleCard } from './List';
import { currencyOf, describe, monthly, nextWeek, ruleContents, SOON_DAYS, type Account, type Category, type Item, type Rule, type Suggestion } from './model';
import './recurring.css';
import { RuleForm } from './RuleForm';
import { RuleSheet } from './RuleSheet';
import { Found, Summary } from './Side';

const DEFAULT_CURRENCIES = ['TWD', 'USD', 'JPY', 'EUR', 'CNY', 'HKD', 'GBP', 'AUD', 'CAD', 'SGD'];

export default function RecurringClient() {
  const { t } = useT();
  const { timezone, canWrite } = useActiveLedger();
  const today = useToday(timezone);
  const wide = useIsDesktop();
  const toast = useToast();
  const rules = useHomeData<Rule[]>('/api/recurring'), categories = useHomeData<Category[]>('/api/categories'), accounts = useHomeData<Account[]>('/api/accounts');
  // 沒讀到時少一塊，不影響清單。
  const home = useHomeData<HomeData>(today ? `/api/home?yearMonth=${today.slice(0, 7)}` : null);
  const found = useHomeData<{ enabled?: boolean; suggestions?: Suggestion[] }>('/api/recurring/suggestions');
  const pinned = useHomeData<{ pinnedCurrencies?: string[]; defaultCurrency?: string }>('/api/user/settings/pinned-currencies');

  const [opened, setOpened] = useState('');
  const [form, setForm] = useState<{ key: number; open: boolean; item: Item | null; suggestion: Suggestion | null } | null>(null);
  const [deletion, setDeletion] = useState<Deletion | null>(null);
  const [working, setWorking] = useState('');
  const { failure, run } = useSubmit();

  const nameless = useCallback((type: string) => t(type === 'income' ? 'features.common.income' : 'features.common.expense'), [t]);
  const items = useMemo(
    () => (rules.data && categories.data && accounts.data && today ? describe(rules.data, categories.data, accounts.data, today, nameless) : null),
    [rules.data, categories.data, accounts.data, today, nameless],
  );
  const parts = [rules, categories, accounts], error = rules.error || categories.error || accounts.error;
  const reload = () => { for (const part of parts) part.reload(); };
  const defaultCurrency = String(pinned.data?.defaultCurrency || 'TWD').toUpperCase();
  const currencies = [...new Set([defaultCurrency, 'TWD', ...(pinned.data?.pinnedCurrencies ?? []), ...(accounts.data ?? []).map(currencyOf), ...DEFAULT_CURRENCIES])];

  const openForm = (item: Item | null, suggestion: Suggestion | null = null) => { setOpened(''); setForm((now) => ({ key: (now?.key ?? 0) + 1, open: true, item, suggestion })); };
  const closeForm = () => setForm((now) => (now ? { ...now, open: false } : now));

  // 伺服器只有「切換」，重試時會切回去，所以先看現在是什麼狀態。
  const toggle = async (item: Item) => {
    const api = ledgerApi(getActiveLedgerId()), want = item.group === 'paused';
    const list = await api.get('/api/recurring');
    if (!Array.isArray(list)) throw new UnclearReply();
    const row = (list as Rule[]).find((rule) => rule.id === item.rule.id);
    if (!row) throw new Refused(t('ui.recurring.gone'));
    if (row.isActive !== want) await api.send('PATCH', `/api/recurring/${item.rule.id}/toggle`);
    toast(t(want ? 'ui.recurring.resumed' : 'ui.recurring.pausedDone', { name: item.name }), 'success');
    notifyDataChanged('recurring');
    focusIfLost('recurring-soon');
  };
  // 每一期只會記一次，重複按也不會多記。
  const catchUp = async () => {
    const { generated } = await ledgerApi(getActiveLedgerId()).send('POST', '/api/recurring/process');
    toast(generated > 0 ? t('ui.recurring.caughtUp', { count: generated }) : t('ui.recurring.nothing'), generated > 0 ? 'success' : 'info');
    notifyDataChanged('transactions');
    focusIfLost('recurring-soon');
  };
  const dismiss = async (item: Suggestion) => {
    await ledgerApi(getActiveLedgerId()).send('POST', '/api/recurring/suggestions/dismiss', { signature: item.signature });
    found.reload();
    focusIfLost('recurring-found');
  };
  const act = async (name: string, work: () => Promise<unknown>) => { setWorking(name); await run(work); setWorking(''); };

  const deletionOf = (item: Item, api: LedgerApi): Deletion => ({
    title: t('ui.recurring.delete.title'), name: item.name, detail: [t(`features.recurring.frequencyLabels.${item.rule.frequency}`), item.account?.name].filter(Boolean).join('・'), amount: <Money value={item.amount} kind={item.rule.type === 'income' ? 'income' : 'expense'} />,
    effects: [t('ui.recurring.delete.stop'), t('ui.recurring.delete.keep'), t('ui.recurring.delete.service')],
    remove: () => removeEdit({ api, url: '/api/recurring', base: item.rule, contents: (rule) => ruleContents(rule, true) }),
    renew: (latest: Rule) => deletionOf(describe([latest], categories.data ?? [], accounts.data ?? [], today, nameless)[0], api),
    done: t('ui.goals.delete.done', { name: item.name }), onDeleted: () => notifyDataChanged('recurring'), focusAfter: 'recurring-soon',
  });
  const askDelete = (item: Item) => {
    setOpened('');
    closeForm();
    setDeletion(deletionOf(item, ledgerApi(getActiveLedgerId())));
  };

  const add = (variant: 'default' | 'outline') => <Button type="button" variant={variant} onClick={() => openForm(null)}><Plus aria-hidden="true" />{t('ui.recurring.add')}</Button>;
  const view = () => {
    if (!items) return null;
    const trouble = items.filter((item) => item.group === 'stopped' || item.group === 'missed');
    const list = items.length ? (
      <>
        <TroubleCard items={trouble} today={today} canWrite={canWrite} busy={working === 'catchUp'} onOpen={(item) => setOpened(item.rule.id)} onFix={(item) => openForm(item)} onCatchUp={() => act('catchUp', catchUp)} />
        {!wide && summary(items)}
        <RuleList items={items} today={today} canWrite={canWrite} resuming={working} onOpen={(item) => setOpened(item.rule.id)} onResume={(item) => act(item.rule.id, () => toggle(item))} />
      </>
    ) : (
      <Card><EmptyState character="pilot" title={t('ui.recurring.empty')} hint={canWrite ? t('ui.recurring.emptyHint') : undefined} action={canWrite ? add('default') : undefined} /></Card>
    );
    const suggestions = found.data?.suggestions ?? [];
    const more = (
      <>
        <Found items={suggestions} today={today} canWrite={canWrite} busy={working} onCreate={(item) => openForm(null, item)} onDismiss={(item) => act(item.signature, () => dismiss(item))} />
        {found.data?.enabled === false && <p className="type-sub px-1 text-text2">{t('features.smartAssist.disabledNotice')}</p>}
      </>
    );
    const beside = wide && (items.length > 0 || suggestions.length > 0);
    return (
      <div className="plan-grid" data-columns={beside ? 2 : 1} data-recurring="">
        <div className="plan-stack">
          {!!error && <Stale error={error} at={Math.min(...parts.map((part) => part.at))} timezone={timezone} onRetry={reload} />}
          <Failure text={failure} />
          {list}
          {!beside && more}
        </div>
        {beside && <div className="plan-stack">{items.length > 0 && summary(items)}{more}</div>}
      </div>
    );
  };
  const summary = (all: Item[]) => <Summary month={monthly(all)} week={nextWeek(all, today, addCalendarDays(today, SOON_DAYS) ?? today)} budget={home.data?.budget?.total ?? 0} />;

  return (
    <div>
      <PageHeader title={t('ui.shell.nav.planning')} actions={canWrite && items && items.length > 0 ? add('outline') : undefined} />
      {view() ?? (error ? <LoadErrorState error={error} onRetry={reload} /> : <RecurringSkeleton />)}
      <RuleSheet
        item={items?.find((item) => item.rule.id === opened) ?? null} today={today} canWrite={canWrite} onClose={() => setOpened('')}
        onEdit={(item) => openForm(item)} onDelete={askDelete} onToggle={toggle} onCatchUp={catchUp}
      />
      {form && (
        <RuleForm
          key={form.key} open={form.open} item={form.item} suggestion={form.suggestion} today={today} accounts={accounts.data ?? []} categories={categories.data ?? []}
          currencies={currencies} defaultCurrency={defaultCurrency} onClose={closeForm} onDelete={askDelete} onExpired={found.reload}
        />
      )}
      <DeleteDialog item={deletion} onClose={() => setDeletion(null)} />
    </div>
  );
}

/** 和真正的內容一樣大，載完不會跳。 */
function RecurringSkeleton() {
  return (
    <div className="plan-grid" data-columns="2">
      <div className="plan-stack"><Card padded={false} className="py-4"><SkeletonRows count={6} /></Card></div>
      <div className="plan-stack max-desktop:hidden"><Card><Loading><Skeleton className="h-6 w-28" /><Skeleton className="mt-2 h-10 w-40" /><Skeleton className="mt-6 h-12 w-full" /></Loading></Card></div>
    </div>
  );
}
