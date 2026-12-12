'use client';

import { useEffect, useRef, useState, type FormEvent } from 'react';
import { KeyRound, ReceiptText, RefreshCw } from 'lucide-react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/Input';
import Select from '@/components/ui/Select';
import { apiDelete, apiGet, apiPost, apiPut } from '@/lib/clientApi';
import type { InvoiceAllocationMethod, InvoiceBindingStatus } from '@/lib/invoiceCore';
import type { InvoiceDetail, InvoiceList } from '@/lib/invoiceStore';
import InvoiceDetails, { invoiceMoney } from './InvoiceDetails';

type Settings = { configured: boolean; connected: boolean; allocationMethod: InvoiceAllocationMethod };
type Filter = 'all' | InvoiceBindingStatus;
type ListState = { requestKey: string; data?: InvoiceList; error?: string };
const FILTERS: Filter[] = ['all', 'unlinked', 'linked'];

export default function InvoicesClient() {
  const { t } = useT();
  const label = (key: string, values?: Record<string, string | number>) => t(`features.invoices.${key}`, values);
  const { ledgers, activeId, selectLedger } = useActiveLedger();
  const shared = ledgers.some((ledger) => ledger.id === activeId && ledger.isShared);
  const personal = ledgers.find((ledger) => ledger.isPersonal);
  const [settings, setSettings] = useState<Settings | null>(null);
  const [method, setMethod] = useState<InvoiceAllocationMethod>('proportional');
  const [token, setToken] = useState('');
  const [period, setPeriod] = useState('');
  const [listState, setListState] = useState<ListState | null>(null);
  const [filter, setFilter] = useState<Filter>('all');
  const [page, setPage] = useState(1);
  const [refresh, setRefresh] = useState(0);
  const [selected, setSelected] = useState('');
  const selectedId = useRef('');
  const [savingInvoices, setSavingInvoices] = useState(() => new Set<string>());
  const [detail, setDetail] = useState<InvoiceDetail | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [detailError, setDetailError] = useState('');
  const [syncResult, setSyncResult] = useState<{ imported: number; matched: number } | null>(null);
  const detailPanel = useRef<HTMLDivElement>(null);
  const requestKey = `${filter}:${page}:${refresh}`;
  const loading = listState?.requestKey !== requestKey;
  const listError = loading ? '' : listState?.error;
  const list = loading || listError ? null : listState?.data;

  function selectInvoice(id: string) {
    if (savingInvoices.has(id)) return;
    selectedId.current = id;
    setSelected(id);
  }

  function changeInvoiceSaving(id: string, saving: boolean) {
    setSavingInvoices((current) => {
      const next = new Set(current);
      if (saving) next.add(id);
      else next.delete(id);
      return next;
    });
  }

  useEffect(() => {
    if (shared) return;
    let active = true;
    apiGet('/api/invoices/settings')
      .then((data: Settings) => {
        if (!active) return;
        setSettings(data);
        setMethod(data.allocationMethod);
      })
      .catch((reason: Error) => { if (active) setError(reason.message); });
    return () => { active = false; };
  }, [shared]);

  useEffect(() => {
    if (shared) return;
    let active = true;
    const query = new URLSearchParams({ page: String(page) });
    if (filter !== 'all') query.set('bindingStatus', filter);
    apiGet('/api/invoices?' + query.toString())
      .then((data: InvoiceList) => {
        if (!active) return;
        const count = filter === 'all' ? data.counts.total : data.counts[filter];
        const lastPage = Math.max(1, Math.ceil(count / data.limit));
        if (page > lastPage) setPage(lastPage);
        setListState({ requestKey, data });
      })
      .catch((reason: Error) => {
        if (active) setListState((previous) => ({ requestKey, data: previous?.data, error: reason.message }));
      });
    return () => { active = false; };
  }, [shared, filter, page, requestKey]);

  useEffect(() => {
    setDetail(null);
    setDetailError('');
    if (!selected || shared) return;
    let active = true;
    apiGet('/api/invoices/' + encodeURIComponent(selected))
      .then((data: InvoiceDetail) => { if (active && selectedId.current === selected) setDetail(data); })
      .catch((reason: Error) => { if (active && selectedId.current === selected) setDetailError(reason.message); });
    return () => { active = false; };
  }, [selected, shared]);

  const openedInvoiceId = detail?.id;
  useEffect(() => {
    if (!openedInvoiceId || !window.matchMedia('(max-width: 1279px)').matches) return;
    detailPanel.current?.scrollIntoView({ block: 'start' });
    detailPanel.current?.focus({ preventScroll: true });
  }, [openedInvoiceId]);

  async function run(action: () => Promise<void>) {
    setBusy(true);
    setError('');
    setSyncResult(null);
    try {
      await action();
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : t('uxTransactionLoadFailed'));
    } finally {
      setBusy(false);
    }
  }

  function saveSettings(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    void run(async () => {
      const next = await apiPut('/api/invoices/settings', {
        allocationMethod: method,
        ...(token.trim() ? { token: token.trim() } : {}),
      }) as Settings;
      setToken('');
      setSettings(next);
    });
  }

  function sync(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    void run(async () => {
      setSyncResult(await apiPost('/api/invoices/sync', period.trim() ? { period: period.trim() } : {}));
      setPage(1);
      setRefresh((version) => version + 1);
      selectInvoice('');
    });
  }

  const unlinked = listState?.data?.counts.unlinked ?? 0;
  const counts = listState?.data?.counts;
  const shown = (filter === 'all' ? counts?.total : counts?.[filter]) ?? 0;
  const pageSize = listState?.data?.limit ?? 30;
  const pageCount = Math.max(1, Math.ceil(shown / pageSize));
  const previousDisabled = loading || page <= 1;
  const nextDisabled = loading || page >= pageCount;

  return (
    <div className="mx-auto max-w-7xl space-y-5">
      <header className="flex items-start gap-3">
        <ReceiptText aria-hidden="true" className="mt-1 size-7 text-[var(--primary-solid)]" />
        <div>
          <h1 className="text-2xl font-bold">{label('title')}</h1>
          <p className="mt-1 text-sm text-[var(--text-secondary)]">{label('unlinkedCount', { count: unlinked })}</p>
        </div>
      </header>
      {shared ? (
        <div className="kawaii-sticker space-y-3 p-5">
          <p>{label('personalOnly')}</p>
          {personal && <Button onClick={() => selectLedger(personal.id)}>{t('ledger.personal')}</Button>}
        </div>
      ) : (
        <>
          <div className="grid items-start gap-4 lg:grid-cols-2">
            <section aria-labelledby="invoice-connection" className="kawaii-sticker p-4 sm:p-5">
              <h2 id="invoice-connection" className="mb-3 flex items-center gap-2 font-semibold">
                <KeyRound aria-hidden="true" size={16} />{label('connection')}
              </h2>
              {settings && !settings.configured && <p className="mb-3 text-sm text-[var(--text-secondary)]">{label('serverSetup')}</p>}
              {settings && (
                <form onSubmit={saveSettings}>
                  <div className="grid gap-x-3 sm:grid-cols-2">
                    <Select label={label('defaultMethod')} value={method} disabled={busy}
                      onChange={(event) => setMethod(event.target.value as InvoiceAllocationMethod)}
                      options={[{ value: 'proportional', label: label('proportional') }, { value: 'manual', label: label('manual') }]} />
                    <Input label={label('providerToken')} type="password" autoComplete="off"
                      placeholder={label(settings.connected ? 'tokenSaved' : 'tokenPlaceholder')}
                      value={token} onChange={(event) => setToken(event.target.value)} disabled={busy || !settings.configured} />
                  </div>
                  <div className="flex flex-wrap gap-2">
                    <Button type="submit" size="sm" disabled={busy}>{label('saveSettings')}</Button>
                    {settings.connected && <Button type="button" size="sm" variant="outline" disabled={busy}
                      onClick={() => void run(async () => {
                        setSettings(await apiDelete('/api/invoices/settings') as Settings);
                        setToken('');
                      })}>{label('disconnect')}</Button>}
                  </div>
                </form>
              )}
            </section>
            <section aria-labelledby="invoice-sync" className="kawaii-sticker p-4 sm:p-5">
              <h2 id="invoice-sync" className="mb-3 flex items-center gap-2 font-semibold">
                <RefreshCw aria-hidden="true" size={16} />{label('syncTitle')}
              </h2>
              <form onSubmit={sync}>
                <Input label={label('period')} value={period} placeholder={label('periodPlaceholder')} inputMode="numeric"
                  pattern="[0-9]{5}" maxLength={5} disabled={busy || !settings?.connected}
                  onChange={(event) => setPeriod(event.target.value)} />
                <Button type="submit" size="sm" disabled={busy || !settings?.connected || !settings.configured}>{label('sync')}</Button>
              </form>
              {syncResult && <p role="status" className="mt-3 text-sm text-[var(--income)]">{label('synced', syncResult)}</p>}
            </section>
          </div>
          {error && <p role="alert" className="text-sm text-[var(--danger)]">{error}</p>}
          <div className="grid items-start gap-4 xl:grid-cols-[minmax(0,2fr)_minmax(0,3fr)]">
            <section aria-labelledby="invoice-list" className="kawaii-sticker min-w-0 p-4 sm:p-5">
              <h2 id="invoice-list" className="mb-3 text-lg font-semibold">{label('list')}</h2>
              <div role="group" aria-label={label('filter')} className="mb-3 flex flex-wrap gap-2">
                {FILTERS.map((option) => (
                  <Button key={option} size="sm" variant={filter === option ? 'secondary' : 'outline'} aria-pressed={filter === option}
                    onClick={() => { setFilter(option); setPage(1); }}>{label(option)}</Button>
                ))}
              </div>
              {loading && <p role="status" className="text-sm text-[var(--text-secondary)]">{label('loading')}</p>}
              {listError && <p role="alert" className="text-sm text-[var(--danger)]">{listError}</p>}
              {!loading && !listError && list?.invoices.length === 0 && (
                <p className="py-5 text-sm text-[var(--text-secondary)]">{label(filter === 'unlinked' ? 'emptyUnlinked' : 'empty')}</p>
              )}
              <ul className="divide-y divide-[var(--border)]">
                {!listError && list?.invoices.map((invoice) => (
                  <li key={invoice.id}>
                    <button type="button" aria-expanded={selected === invoice.id}
                      disabled={savingInvoices.has(invoice.id)}
                      className="flex w-full items-center justify-between gap-3 rounded-lg px-2 py-3 text-start transition-colors hover:bg-[var(--surface-hover)] aria-expanded:bg-[var(--primary-light-bg)] disabled:opacity-70"
                      onClick={() => selectInvoice(invoice.id)}>
                      <span className="min-w-0">
                        <span className="block truncate font-semibold">{invoice.sellerName || label('unknownSeller')}</span>
                        <span className="block text-xs text-[var(--text-secondary)]">{invoice.issueDate} · {invoice.invoiceNumber}</span>
                        <span className="mt-1 block text-xs text-[var(--text-secondary)]">{label(invoice.matchReason ?? 'linked')}</span>
                      </span>
                      <span className="shrink-0 font-semibold tabular-nums">{invoiceMoney.format(invoice.invoiceTotal)}</span>
                    </button>
                  </li>
                ))}
              </ul>
              {(pageCount > 1 || page > 1) && (
                <nav aria-label={label('pagination')} className="mt-3 flex items-center justify-between gap-2">
                  <Button size="sm" variant="outline" aria-disabled={previousDisabled} className="aria-disabled:opacity-50"
                    onClick={() => { if (!previousDisabled) setPage(page - 1); }}>{label('previous')}</Button>
                  <span className="text-xs tabular-nums">{page} / {pageCount}</span>
                  <Button size="sm" variant="outline" aria-disabled={nextDisabled} className="aria-disabled:opacity-50"
                    onClick={() => { if (!nextDisabled) setPage(page + 1); }}>{label('next')}</Button>
                </nav>
              )}
            </section>
            {detail?.id === selected && (
              <div ref={detailPanel} tabIndex={-1} className="min-w-0 scroll-mt-20">
                <InvoiceDetails key={detail.id} invoice={detail}
                  onClose={() => selectInvoice('')}
                  onSavingChange={(saving) => changeInvoiceSaving(detail.id, saving)}
                  onChange={(next) => {
                    if (selectedId.current === next.id) setDetail(next);
                    setRefresh((version) => version + 1);
                  }} />
              </div>
            )}
            {selected && detail?.id !== selected && <p role={detailError ? 'alert' : 'status'} className="text-sm text-[var(--text-secondary)]">
              {detailError || label('loading')}
            </p>}
          </div>
        </>
      )}
    </div>
  );
}
