'use client';

import { useMemo, useState } from 'react';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { SearchField, SelectField } from '@/components/ui/Field';
import { Money } from '@/components/ui/Money';
import { Row } from '@/components/ui/Row';
import { Segmented } from '@/components/ui/Segmented';
import { SkeletonRows } from '@/components/ui/Skeleton';
import type { InvoiceSummary } from '@/types/api';
import { Note } from '../data-transfer/Note';
import { shortDate } from '../transactions/list/filters';
import { groupByPeriod, matchesSearch, periodOf, recentPeriods } from './model';
import type { useInvoicePages } from './useInvoicePages';
import { useWords } from './useWords';

export type Tab = 'todo' | 'linked' | 'skipped' | 'all';
const TABS: Tab[] = ['todo', 'linked', 'skipped', 'all'];
/** 一次多看幾張。全部列出來時，三百張的清單在手機上會卡。 */
const STEP = 50;
/** 可以直接選的期別：兩年。更早的用搜尋找。 */
const PERIODS = 12;

export function InvoiceList({ tab, onTab, rows, source, today, counts, search, onSearch, period, onPeriod, openId, onOpen, onSync }: {
  tab: Tab; onTab: (tab: Tab) => void;
  rows: readonly InvoiceSummary[]; source: ReturnType<typeof useInvoicePages>; today: string;
  counts?: Record<Tab, number>;
  search: string; onSearch: (value: string) => void;
  period: string; onPeriod: (value: string) => void;
  openId: string | null; onOpen: (id: string) => void;
  onSync?: boolean;
}) {
  const { t, periodName } = useWords();
  const [step, setStep] = useState({ key: '', count: STEP });
  const key = `${tab}:${period}:${search}`;
  const limit = step.key === key ? step.count : STEP;
  const filtered = !!search.trim() || !!period;
  const found = useMemo(() => rows.filter((invoice) => (!period || periodOf(invoice.issueDate) === period) && matchesSearch(invoice, search)), [rows, period, search]);
  const shown = found.slice(0, limit);
  const groups = useMemo(() => groupByPeriod(shown), [shown]);
  const periods = useMemo(() => [...new Set([...(today ? recentPeriods(today, PERIODS) : []), ...rows.map((invoice) => periodOf(invoice.issueDate))])].sort((a, b) => Number(b) - Number(a)), [rows, today]);

  const { data, error, loading } = source;
  const more = !!data?.more;
  const waiting = !data && !error;
  const status = (invoice: InvoiceSummary) => {
    if (invoice.bindingStatus === 'linked') return t('ui.invoices.status.linked');
    if (invoice.fullyVoucherCovered) return t('ui.invoices.status.covered');
    if (invoice.ignored) return t('ui.invoices.status.skipped');
    if (invoice.invoiceTotal === 0) return t('ui.invoices.status.zero');
    return t(`ui.invoices.status.${invoice.matchReason ?? 'pending'}`);
  };
  const clear = () => { onSearch(''); onPeriod(''); };

  return (
    <section aria-labelledby="invoice-list">
      <h2 id="invoice-list" tabIndex={-1} className="sr-only">{t('ui.invoices.list')}</h2>
      <div className="inv-filters">
        <Segmented label={t('ui.invoices.tabs')} value={tab} onChange={onTab} options={TABS.map((value) => ({ value, label: <>{t(`ui.invoices.tab.${value}`)}{counts && <span className="ms-1.5 text-[0.8125rem] tabular-nums">{counts[value]}</span>}</> }))} />
        <div className="inv-find">
          <SearchField label={t('ui.invoices.search')} value={search} onChange={onSearch} className="inv-search" />
          <SelectField label={<span className="sr-only">{t('ui.invoices.periodFilter')}</span>} className="inv-period" value={period} onChange={(event) => onPeriod(event.target.value)} options={[{ value: '', label: t('ui.invoices.everyPeriod') }, ...periods.map((value) => ({ value, label: periodName(value) }))]} />
        </div>
      </div>
      {error && data ? <Note tone="warn" role="alert" className="mb-3" action={<Button type="button" variant="outline" onClick={() => void source.reload()}>{t('ui.core.tryAgain')}</Button>}>{t('ui.invoices.stale')}</Note> : null}
      <p role="status" className={filtered ? 'type-body pb-2 text-text2' : 'sr-only'}>
        {!waiting && filtered && (loading && more ? t('ui.invoices.searching', { count: found.length }) : t('ui.invoices.found', { count: found.length }))}
      </p>
      {error && !data ? <Card><ErrorState error={error} onRetry={() => void source.reload()} /></Card> : (
        <Card padded={false}>
          {waiting && <SkeletonRows count={6} />}
          {!waiting && found.length === 0 && !(loading && more) && (
            filtered ? <EmptyState compact title={t('ui.invoices.empty.filtered')} action={<Button type="button" variant="outline" onClick={clear}>{t('ui.invoices.empty.clear')}</Button>} />
              : <EmptyState character={tab === 'todo' ? 'pilot' : 'cat'} compact={tab !== 'todo'} title={t(`ui.invoices.empty.${tab === 'todo' && !counts?.all ? 'nothing' : tab}`)} hint={t(tab === 'todo' && !counts?.all ? (onSync ? 'ui.invoices.empty.nothingHint' : 'ui.invoices.empty.connectHint') : `ui.invoices.empty.${tab}Hint`)} />
          )}
          {groups.map((group) => (
            <section key={group.period} aria-label={periodName(group.period)} className="inv-group">
              <h3 className="inv-group-head">{periodName(group.period)}</h3>
              <ul className="ui-pairs">
                {group.invoices.map((invoice) => (
                  <li key={invoice.id} data-invoice={invoice.id}>
                    <Row
                      title={invoice.sellerName.trim() || t('features.invoices.unknownSeller')} selected={openId === invoice.id} onClick={() => onOpen(invoice.id)}
                      detail={<>{shortDate(invoice.issueDate, today || invoice.issueDate)} · {status(invoice)}</>} amount={<Money value={invoice.invoiceTotal} />} className="inv-row"
                    />
                  </li>
                ))}
              </ul>
            </section>
          ))}
        </Card>
      )}
      {(found.length > shown.length || (more && !loading && !filtered)) && (
        <div className="flex flex-col items-center gap-2 pt-5 text-center">
          <p className="type-sub text-text2">{t('ui.invoices.shown', { count: shown.length, total: filtered || !counts ? found.length : counts[tab] })}</p>
          <Button type="button" variant="outline" onClick={() => { setStep({ key, count: limit + STEP }); if (found.length <= limit + STEP && more && !filtered) void source.readMore(); }}>{t('ui.invoices.more')}</Button>
        </div>
      )}
    </section>
  );
}

