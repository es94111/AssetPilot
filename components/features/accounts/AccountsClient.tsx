'use client';

import { Pencil, Plus, Power, Trash2 } from 'lucide-react';
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { useBox } from '@/components/charts/hooks';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import PageHeader from '@/components/layout/PageHeader';
import { ErrorState, LoadErrorState } from '@/components/ui/AsyncState';
import { Button, IconButton } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { ListMotion } from '@/components/ui/ListMotion';
import { Presence } from '@/components/ui/Presence';
import { SkeletonRows } from '@/components/ui/Skeleton';
import { useToast } from '@/components/ui/Toast';
import { getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import type { HomeData } from '@/types/api';
import { Stale } from '../home/Notices';
import { useHomeData } from '../home/useHomeData';
import { useIsDesktop } from '../transactions/list/urlState';
import './accounts.css';
import { AccountPanel } from './detail/AccountPanel';
import { DetailBody } from './detail/DetailBody';
import { AccountForm } from './form/AccountFormSheet';
import { DeleteAccount } from './form/DeleteAccount';
import { AccountGroup } from './list/AccountGroups';
import { Overview } from './list/Overview';
import { SortMenu } from './list/SortMenu';
import { groupAccounts, hasNoRate, isCard, type Account, type Group, type Rates } from './model';
import { RatesCard } from './rates/RatesCard';
import { RateSheet } from './rates/RateSheet';
import { RepaySheet } from './repay/RepaySheet';
import { isConflict, isUncertain, write } from './save';
import { useArrangement } from './useArrangement';
import { useLedgerToday } from './useLedgerToday';
import { useOpenAccount } from './useOpenAccount';
import { useWords } from './words';

/** 內容寬到這個程度才分兩欄：左邊銀行與證券，右邊信用卡與匯率。打開明細後變窄就回到一欄。 */
const TWO_COLUMNS = 880;
type Dialogs = { kind: 'add' } | { kind: 'edit' | 'delete'; id: string } | { kind: 'repay'; preferred?: string } | { kind: 'rate'; currency: string } | null;

/** 焦點放回清單的那一列。已經不在的話放到標題。 */
function focusRow(id: string | null) {
  const row = id && document.querySelector<HTMLElement>(`[data-account="${CSS.escape(id)}"] button`);
  (row || document.getElementById('accounts-list'))?.focus({ preventScroll: true });
}

export default function AccountsClient() {
  const { t, reason } = useWords();
  const show = useToast();
  const { canWrite, timezone, activeId } = useActiveLedger();
  const desktop = useIsDesktop();
  const { ref, width, zoom } = useBox<HTMLDivElement>();
  const accounts = useHomeData<Account[]>('/api/accounts');
  const home = useHomeData<HomeData>('/api/home');
  const rates = useHomeData<Rates>('/api/exchange-rates');
  const reloadAll = () => { accounts.reload(); home.reload(); rates.reload(); };
  const today = useLedgerToday(timezone, reloadAll);
  const [arrangement, arrange] = useArrangement(activeId);
  const { openId, open, close } = useOpenAccount(desktop);
  const [dialog, setDialog] = useState<Dialogs>(null);
  const [toggling, setToggling] = useState(false);

  const list = accounts.data;
  const table = useMemo(() => rates.data?.rates ?? [], [rates.data]);
  const groups = useMemo(() => groupAccounts(list ?? [], arrangement, table), [list, arrangement, table]);
  const missing = useMemo(() => (rates.data ? [...new Set((list ?? []).filter((account) => hasNoRate(account, table)).map(({ currency }) => currency))] : []), [list, rates.data, table]);
  const current = list?.find(({ id }) => id === openId) ?? null;
  const chosen = dialog && 'id' in dialog ? list?.find(({ id }) => id === dialog.id) : undefined;

  /** 最後操作的那一列。一欄和兩欄切換時清單會重新排，焦點要放回同一列。 */
  const lastRow = useRef<string | null>(null);
  const openRow = useCallback((id: string) => { lastRow.current = id; open(id); }, [open]);
  const closePanel = useCallback(() => { lastRow.current = openId; close(); if (desktop) requestAnimationFrame(() => focusRow(openId)); }, [close, desktop, openId]);
  useEffect(() => {
    if (!desktop) return;
    const onKeyDown = (event: KeyboardEvent) => {
      // 用鍵盤打開的人接著要看內容，焦點跟到面板。
      if (event.key === 'Enter' && event.target instanceof Element && event.target.closest('[data-account]')) requestAnimationFrame(() => requestAnimationFrame(() => document.getElementById('account-detail')?.focus({ preventScroll: true })));
      if (!openId || event.key !== 'Escape' || event.defaultPrevented || event.isComposing) return;
      // 有對話框、面板或選單打開時，按鍵歸它們。
      if (document.querySelector('[data-slot="dialog-content"], .ui-sheet, .acct-menu, .shell-menu, .tx-pop')) return;
      closePanel();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [desktop, openId, closePanel]);

  async function toggleCard(account: Account) {
    const on = !account.isActive;
    setToggling(true);
    try {
      await write('PATCH', `/api/accounts/${encodeURIComponent(account.id)}`, { isActive: on, expectedUpdatedAt: account.updatedAt }, getActiveLedgerId(), (reply) => reply?.ok === true);
      show(t(on ? 'ui.accounts.card.enabled' : 'ui.accounts.card.disabled', { name: account.name }), 'success');
    } catch (failure) {
      show(isConflict(failure) ? t('ui.accounts.card.outdated') : isUncertain(failure) ? t('ui.accounts.card.unsure') : reason(failure), 'error');
    }
    notifyDataChanged('accounts');
    setToggling(false);
  }

  const wide = width >= TWO_COLUMNS * zoom;
  const card = (group: Group) => <AccountGroup key={group.id} group={group} today={today} openId={openId} canWrite={canWrite} rates={table} onOpen={openRow} onRepay={canWrite ? () => setDialog({ kind: 'repay' }) : undefined} />;
  const side = (group: Group) => group.id === 'cards' || group.id === 'inactive';
  // 只有信用卡或只有銀行時，分兩欄會空一邊，信用卡就留在左邊。
  const split = wide && groups.some((group) => !side(group));
  useLayoutEffect(() => { if (lastRow.current && document.activeElement === document.body) focusRow(lastRow.current); }, [split]);
  // 打開明細後清單變成一欄，選到的那一列可能跑到畫面外。
  useEffect(() => {
    if (desktop && openId) requestAnimationFrame(() => document.querySelector(`[data-account="${CSS.escape(openId)}"]`)?.scrollIntoView({ block: 'nearest' }));
  }, [desktop, openId, split]);
  const ratesCard = <RatesCard key="rates" rates={rates} missing={missing} timezone={timezone} canWrite={canWrite} onEdit={(currency) => setDialog({ kind: 'rate', currency })} />;

  const dialogs = (
    <>
      <Presence>{canWrite && dialog?.kind === 'add' && <AccountForm accounts={list ?? []} rates={table} onClose={() => setDialog(null)} onSaved={() => {}} />}</Presence>
      <Presence>{canWrite && dialog?.kind === 'edit' && chosen && <AccountForm key={chosen.id} account={chosen} accounts={list ?? []} rates={table} onClose={() => setDialog(null)} onSaved={() => {}} />}</Presence>
      <Presence>{canWrite && dialog?.kind === 'delete' && chosen && <DeleteAccount account={chosen} accounts={list ?? []} onClose={() => setDialog(null)} onDeleted={() => { lastRow.current = null; setDialog(null); close(); requestAnimationFrame(() => focusRow(null)); }} />}</Presence>
      <Presence>{canWrite && dialog?.kind === 'repay' && <RepaySheet accounts={list ?? []} rates={table} today={today} preferred={dialog.preferred} onClose={() => setDialog(null)} />}</Presence>
      <Presence>{canWrite && dialog?.kind === 'rate' && <RateSheet currency={dialog.currency} rates={table} autoUpdate={!!rates.data?.settings.autoUpdate} onClose={() => setDialog(null)} />}</Presence>
    </>
  );

  return (
    <div className="acct-page" data-panel={(desktop && openId) || undefined} data-columns={split ? 2 : 1}>
      <PageHeader
        title={t('ui.shell.nav.accounts')}
        actions={canWrite && list?.length ? <Button type="button" variant="outline" onClick={() => setDialog({ kind: 'add' })}><Plus strokeWidth={1.75} aria-hidden="true" />{t('features.accounts.addAccount')}</Button> : undefined}
      />
      {accounts.error && !list ? <LoadErrorState error={accounts.error} onRetry={reloadAll} /> : list?.length === 0 ? (
        <div className="acct-stack">
          {!!home.data?.netWorth.total && <Overview home={home} accounts={list} rates={table} />}
          <Card><EmptyState character="pilot" title={t(canWrite ? 'ui.accounts.empty.title' : 'ui.accounts.empty.viewer')} hint={canWrite ? t('ui.accounts.empty.hint') : undefined} action={canWrite ? <Button type="button" onClick={() => setDialog({ kind: 'add' })}>{t('features.accounts.addAccount')}</Button> : undefined} /></Card>
          {ratesCard}
        </div>
      ) : (
        <>
          <Overview home={home} accounts={list} rates={table} />
          {!!accounts.error && list && <div className="mb-4"><Stale error={accounts.error} at={accounts.at} timezone={timezone} onRetry={reloadAll} /></div>}
          <div ref={ref} className="acct-body">
            <div className="acct-list-head">
              <h2 id="accounts-list" tabIndex={-1} className="type-section outline-none">{t('ui.shell.nav.accounts')} <span className="type-body font-normal text-text2">{list && t('ui.accounts.count', { count: list.length })}</span></h2>
              {list && list.length > 1 && <SortMenu accounts={list} arrangement={arrangement} onChange={arrange} />}
            </div>
            {!list ? <Card padded={false}><SkeletonRows count={6} /></Card> : <ListMotion version={accounts.at} scope={`${split}${arrangement.sort}${arrangement.ids}`}>{split ? (
              <div className="acct-columns">
                <div>{groups.filter((group) => !side(group)).map(card)}</div>
                <div>{groups.filter(side).map(card)}{ratesCard}</div>
              </div>
            ) : <div className="acct-stack">{groups.map(card)}{ratesCard}</div>}</ListMotion>}
          </div>
        </>
      )}
      <Presence swap>{openId && list && (
        <AccountPanel
          id={openId} desktop={desktop} onClose={closePanel} dialogs={dialogs}
          footer={current && canWrite && (
            <>
              <Button type="button" variant="outline" onClick={() => setDialog({ kind: 'edit', id: current.id })}><Pencil strokeWidth={1.75} aria-hidden="true" />{t('ui.accounts.detail.edit')}</Button>
              {isCard(current) && <Button type="button" variant="outline" loading={toggling} onClick={() => toggleCard(current)}><Power strokeWidth={1.75} aria-hidden="true" />{t(current.isActive ? 'ui.accounts.card.disable' : 'ui.accounts.card.enable')}</Button>}
              <IconButton label={t('ui.accounts.detail.delete')} icon={<Trash2 strokeWidth={1.75} />} className="acct-delete text-danger hover:bg-danger-soft hover:text-danger" onClick={() => setDialog({ kind: 'delete', id: current.id })} />
            </>
          )}
        >
          {current ? (
            <DetailBody
              key={current.id} account={current} accounts={list} rates={table} today={today} canWrite={canWrite} onOpen={openRow}
              onEdit={() => setDialog({ kind: 'edit', id: current.id })} onRepay={(preferred) => setDialog({ kind: 'repay', preferred })} onRate={(currency) => setDialog({ kind: 'rate', currency })}
            />
          ) : <ErrorState className="px-0" title={t('ui.accounts.detail.missing')} hint={t('ui.accounts.detail.missingHint')} />}
        </AccountPanel>
      )}</Presence>
      {!(openId && list) && dialogs}
    </div>
  );
}
