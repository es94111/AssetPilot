'use client';

import { Settings2 } from 'lucide-react';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import PageHeader from '@/components/layout/PageHeader';
import { LoadErrorState, PageSkeleton } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { Presence } from '@/components/ui/Presence';
import { useApiData } from '@/hooks/useApiData';
import { apiGet } from '@/lib/clientApi';
import type { InvoiceBindingStatus, InvoiceDetail } from '@/types/api';
import { useLedgerToday } from '../accounts/useLedgerToday';
import { useIsDesktop } from '../transactions/list/urlState';
import '../transactions/list/tx.css';
import { ConnectionSheet, type ConnectionSettings } from './ConnectionSheet';
import { InvoiceList, type Tab } from './InvoiceList';
import { InvoicePanel } from './InvoicePanel';
import './invoices.css';
import { isPending, nextAfter, periodStart } from './model';
import { SyncBar } from './SyncBar';
import { useInvoicePages } from './useInvoicePages';
import { useMoveSkipped } from './useMoveSkipped';
import { useWords } from './useWords';

const loadSettings = (): Promise<ConnectionSettings> => apiGet('/api/invoices/settings');

/** 焦點放回清單的那一張，已經不在的話放到清單標題。 */
function focusRow(id: string | null) {
  const row = id && document.querySelector<HTMLElement>(`[data-invoice="${CSS.escape(id)}"] button`);
  (row || document.getElementById('invoice-list'))?.focus({ preventScroll: true });
}

export default function InvoicesClient() {
  const { t } = useWords();
  const { ledgers, activeId, error } = useActiveLedger();
  const active = ledgers.find((ledger) => ledger.id === activeId);
  // 還不知道是哪一本時先等一下。帳本晚一點才讀到的話整頁會重來，剛打的搜尋字就不見了，發票也會讀兩次。
  if (!activeId && !error) return <PageSkeleton />;
  return (
    <div className="inv-page">
      {active?.isShared ? <><PageHeader title={t('ui.tx.title')} /><PersonalOnly /></> : <PersonalInvoices key={activeId} />}
    </div>
  );
}

function PersonalOnly() {
  const { t } = useWords();
  const { ledgers, selectLedger } = useActiveLedger();
  const personal = ledgers.find((ledger) => ledger.isPersonal);
  return (
    <Card>
      <EmptyState character="pilot" title={t('ui.invoices.shared.title')} hint={t('ui.invoices.shared.hint')} action={personal && <Button type="button" onClick={() => selectLedger(personal.id)}>{t('ui.invoices.shared.switch')}</Button>} />
    </Card>
  );
}

function PersonalInvoices() {
  const { t } = useWords();
  const { activeId, timezone } = useActiveLedger();
  const desktop = useIsDesktop();
  const [tab, setTab] = useState<Tab>('todo');
  const [search, setSearch] = useState('');
  const [period, setPeriod] = useState('');
  const [openId, setOpenId] = useState<string | null>(null);
  const [settingsOpen, setSettingsOpen] = useState(false);
  const settings = useApiData(loadSettings);
  const today = useLedgerToday(timezone, () => {});

  // 還沒綁定的一定全部讀進來，才能一張一張處理完；其他的要找東西時才往前讀。
  const until = search.trim() ? '' : period ? periodStart(period) : null;
  const unlinked = useInvoicePages('unlinked', '', true);
  const other: InvoiceBindingStatus | 'all' = tab === 'all' ? 'all' : 'linked';
  const rest = useInvoicePages(other, until, tab === 'all' || tab === 'linked');

  const open = unlinked.data?.invoices;
  const todo = useMemo(() => (open ?? []).filter(isPending), [open]);
  const aside = useMemo(() => (open ?? []).filter((invoice) => !isPending(invoice)), [open]);
  const source = tab === 'todo' || tab === 'skipped' ? unlinked : rest;
  const rows = tab === 'todo' ? todo : tab === 'skipped' ? aside : rest.data?.invoices ?? [];
  const counts = unlinked.data?.counts;

  const lastOpen = useRef<string | null>(null);
  const openInvoice = useCallback((id: string) => { lastOpen.current = id; setOpenId(id); }, []);
  const close = useCallback(() => {
    setOpenId(null);
    // 手機的面板關閉後會自己把焦點還給那一列；那一列已經不在清單裡時，要另外接住。
    if (desktop) requestAnimationFrame(() => focusRow(lastOpen.current));
    else window.setTimeout(() => { if (document.activeElement === document.body) focusRow(lastOpen.current); }, 500);
  }, [desktop]);
  const inTodo = openId !== null && todo.some((invoice) => invoice.id === openId);

  /** 這一張決定好了：在「待確認」裡就接著看下一張，沒有下一張就關上。 */
  const advance = useCallback((id: string) => {
    if (tab !== 'todo') return;
    const next = nextAfter(todo.map((invoice) => invoice.id), id);
    if (next) openInvoice(next);
    else { lastOpen.current = null; close(); }
  }, [close, openInvoice, tab, todo]);
  const changed = useCallback((next: InvoiceDetail) => { unlinked.replace(next); rest.replace(next); }, [unlinked, rest]);
  useMoveSkipped(activeId, unlinked.data && !unlinked.data.more ? unlinked.data.invoices : null, changed);

  useEffect(() => {
    if (!desktop || !openId) return;
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key !== 'Escape' || event.defaultPrevented || event.isComposing) return;
      if (document.querySelector('[data-slot="dialog-content"], .ui-sheet, .shell-menu')) return;
      close();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [desktop, openId, close]);

  const connected = settings.data?.connected && settings.data.configured;
  const first = todo[0];
  const nothing = counts?.total === 0;
  return (
    <>
      <PageHeader
        title={t('ui.tx.title')}
        actions={<Button type="button" variant="outline" onClick={() => setSettingsOpen(true)}><Settings2 strokeWidth={1.75} aria-hidden="true" />{t('ui.invoices.settings.open')}</Button>}
      />
      {unlinked.error && !unlinked.data ? <LoadErrorState error={unlinked.error} onRetry={unlinked.reload} /> : (
        <>
          <section className="inv-summary" aria-busy={!counts || undefined}>
            <div className="min-w-0">
              <h2 className="inv-headline">{!counts ? <span className="ui-skeleton inline-block h-8 w-56 align-middle" /> : counts.pending ? t('ui.shell.todo.invoices', { count: counts.pending }) : t(nothing ? 'ui.invoices.none' : 'ui.invoices.allDone')}</h2>
              {counts && counts.unlinked > counts.pending && <p className="type-body mt-1 text-text2">{t('ui.invoices.skippedOf', { count: counts.unlinked - counts.pending })}</p>}
            </div>
            {first && !openId && <Button type="button" variant="secondary" onClick={() => { setTab('todo'); setSearch(''); setPeriod(''); openInvoice(first.id); }}>{t('ui.invoices.start')}</Button>}
          </section>
          <SyncBar settings={settings} today={today} onSettings={() => setSettingsOpen(true)} onSynced={unlinked.reload} />
          {!(nothing && !connected) && (
            <InvoiceList
              tab={tab} onTab={(next) => { setTab(next); setOpenId(null); }} rows={rows} source={source} today={today}
              counts={counts && { todo: counts.pending, linked: counts.linked, skipped: counts.unlinked - counts.pending, all: counts.total }}
              search={search} onSearch={setSearch} period={period} onPeriod={setPeriod}
              openId={openId} onOpen={openInvoice} onSync={connected}
            />
          )}
        </>
      )}
      <Presence swap>{openId && (
        <InvoicePanel
          id={openId} desktop={desktop} today={today}
          position={inTodo ? { at: todo.findIndex((invoice) => invoice.id === openId) + 1, of: todo.length } : null}
          onChanged={changed} onDecided={advance} onClose={close}
        />
      )}</Presence>
      <Presence>{settingsOpen && <ConnectionSheet key={settings.data ? 'ready' : 'waiting'} settings={settings.data} error={settings.error} onSaved={settings.reload} onClose={() => setSettingsOpen(false)} />}</Presence>
    </>
  );
}
