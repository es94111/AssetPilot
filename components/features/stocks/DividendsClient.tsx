'use client';

import { Download, Ellipsis, Upload } from 'lucide-react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useMemo, useRef, useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, buttonVariants, IconButton } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { Presence } from '@/components/ui/Presence';
import { DividendHead, DividendRow } from './dividends/DividendRow';
import { dividendYear } from './dividends/dividendYear';
import { SyncCard } from './dividends/SyncCard';
import { YearChart, YearTotal } from './dividends/YearSummary';
import { DividendForm } from './shared/DividendForm';
import { InvestPage } from './shared/InvestPage';
import { Menu } from './shared/Menu';
import { countMonths, Months } from './shared/Months';
import { Pager, readSize } from './shared/Pager';
import { RecordDialogs, type Editing } from './shared/RecordDialogs';
import { RecordFilters } from './shared/RecordFilters';
import { groupByMonth, isFiltered, matchesRecord, pageOf, type ListedDividend, type ListedTrade } from './shared/records';
import styles from './shared/tabs.module.css';
import { useDownload } from './shared/useDownload';
import { usePortfolio, useRows } from './shared/useRows';
import { useToday } from './shared/useToday';
import { useRecordFilter } from './shared/useUrlState';

const NONE: readonly never[] = [];
const yearIn = (row: { date: string }) => Number(row.date.slice(0, 4));

/** 股利：今年已領與預計、12 個月長條、自動查股利與每一筆。 */
export default function DividendsClient() {
  const { t } = useT();
  const router = useRouter();
  const { canWrite, timezone } = useActiveLedger();
  const today = useToday(timezone);
  // 預估要知道當時有幾股，所以買賣也要讀。
  const dividends = useRows<ListedDividend>('/api/stock-dividends'), trades = useRows<ListedTrade>('/api/stock-transactions'), portfolio = usePortfolio();
  const { params, set, filter, change } = useRecordFilter();
  const { busy, download } = useDownload();
  const [doing, setDoing] = useState<Editing | { kind: 'add' } | null>(null);
  const list = useRef<HTMLDivElement>(null);

  const all: readonly ListedDividend[] = dividends.value ?? NONE, stocks = portfolio.value?.stocks ?? NONE, bought = trades.value ?? NONE;
  const thisYear = Number(today.slice(0, 4)), years = all.map(yearIn);
  const first = Math.min(thisYear, ...years), last = Math.max(thisYear, ...years);
  const wanted = Number(params.get('year')), year = wanted >= first && wanted <= last ? wanted : thisYear;
  const searching = isFiltered(filter), size = readSize(params.get('pageSize'));
  const rows = useMemo(() => all.filter((row) => (searching ? matchesRecord(row, filter) : yearIn(row) === year)), [all, searching, filter, year]);
  const page = pageOf(rows, Number(params.get('page')), size);
  const months = useMemo(() => groupByMonth(page.rows, (row) => row.date), [page.rows]);
  const counts = useMemo(() => countMonths(rows), [rows]);
  const data = useMemo(() => dividendYear({ year, today, dividends: all, stocks, trades: bought }), [year, today, all, stocks, bought]);

  const go = (next: number) => {
    set({ page: next > 1 ? String(next) : '' });
    list.current?.focus({ preventScroll: true });
    list.current?.scrollIntoView({ block: 'start' });
  };
  /** 按了長條：移到那個月的紀錄，不在這一頁就先換頁。 */
  const showMonth = (index: number) => {
    const id = `${year}-${String(index + 1).padStart(2, '0')}`, at = rows.findIndex((row) => row.date.startsWith(id));
    if (at < 0) return;
    const target = Math.floor(at / size) + 1;
    if (target !== page.page) set({ page: target > 1 ? String(target) : '' });
    setTimeout(() => document.getElementById(`month-${id}`)?.scrollIntoView({ block: 'start' }), 60);
  };
  const range = new URLSearchParams({ ...(filter.from && { dateFrom: filter.from }), ...(filter.to && { dateTo: filter.to }) }).toString();
  const add = () => setDoing({ kind: 'add' });
  const icon = { strokeWidth: 1.75 };

  return (
    <InvestPage
      sources={[dividends, trades, portfolio]}
      actions={(
        <>
          {canWrite && stocks.length > 0 && <Button type="button" variant="outline" onClick={add}>{t('ui.invest.dividend')}</Button>}
          <Menu
            title={t('ui.invest.more')} trigger={<IconButton label={t('ui.invest.more')} icon={<Ellipsis />} />}
            actions={[
              { id: 'export', label: t('ui.invest.list.export'), hint: t(range ? 'ui.invest.list.exportRange' : 'ui.invest.list.exportAll'), icon: <Download {...icon} />, disabled: busy || !all.length, onPick: () => void download(`/api/stock-dividends/export${range && `?${range}`}`) },
              ...(canWrite ? [{ id: 'import', label: t('ui.invest.list.import'), icon: <Upload {...icon} />, onPick: () => router.push('/settings/export') }] : []),
            ]}
          />
        </>
      )}
    >
      {() => (
        <>
          {!all.length ? (
            <Card>
              <EmptyState
                title={t('ui.invest.div.empty')} hint={canWrite ? t(stocks.length ? 'ui.invest.div.emptyHint' : 'ui.invest.div.emptyNoStock') : undefined}
                action={canWrite && (stocks.length ? <Button type="button" onClick={add}>{t('ui.invest.dividend')}</Button> : <Link href="/stocks/portfolio" className={buttonVariants({ variant: 'outline' })}>{t('ui.invest.div.toHoldings')}</Link>)}
              />
            </Card>
          ) : (
            <>
              {!searching && <YearTotal year={year} data={data} first={first} last={last} onYear={(next) => set({ year: next === thisYear ? '' : String(next), page: '' })} />}
              <div className={searching ? styles.sections : styles.year}>
                {!searching && <YearChart year={year} data={data} today={today} onMonth={showMonth} />}
                <div ref={list} tabIndex={-1} className={`${styles.sections} scroll-mt-32 outline-none`} data-testid="dividends">
                  <RecordFilters stocks={stocks} filter={filter} today={today} onChange={change} />
                  {!rows.length ? (
                    <Card><EmptyState compact title={t(searching ? 'ui.invest.list.noMatch' : 'ui.invest.div.noneInYear', { year })} action={searching && <Button type="button" variant="outline" onClick={() => change({ keyword: '', stockId: '', from: '', to: '' })}>{t('ui.invest.list.clear')}</Button>} /></Card>
                  ) : (
                    <>
                      {searching && <p className="type-sub px-1 text-text2 tabular-nums">{t('ui.invest.list.found', { count: rows.length.toLocaleString('zh-TW') })}</p>}
                      <Months
                        months={months} counts={counts} today={today} kind="dividends" head={<DividendHead />}
                        row={(row) => {
                          const stock = stocks.find(({ id }) => id === row.stock_id);
                          return <DividendRow dividend={row} today={today} onOpen={canWrite && stock ? () => setDoing({ kind: 'edit', stock, item: { kind: 'dividend', id: row.id, date: row.date, dividend: row } }) : undefined} />;
                        }}
                      />
                      <Pager page={page.page} pages={page.pages} size={size} total={rows.length} onPage={go} onSize={(next) => set({ pageSize: next === 50 ? '' : String(next), page: '' })} />
                    </>
                  )}
                </div>
                {canWrite && <SyncCard />}
              </div>
            </>
          )}
          {canWrite && !all.length && stocks.length > 0 && <SyncCard />}
          <Presence>{doing?.kind === 'add' && <DividendForm stocks={stocks} stockId={filter.stockId || undefined} onClose={() => setDoing(null)} />}</Presence>
          <Presence>{(doing?.kind === 'edit' || doing?.kind === 'remove') && <RecordDialogs doing={doing} stocks={stocks} onChange={setDoing} onDeleted={() => setTimeout(() => list.current?.focus(), 300)} />}</Presence>
        </>
      )}
    </InvestPage>
  );
}
