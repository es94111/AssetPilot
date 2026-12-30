'use client';

import { Download, Ellipsis, ListChecks, TrendingDown, Upload } from 'lucide-react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useMemo, useRef, useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, buttonVariants, IconButton } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { Money } from '@/components/ui/Money';
import { Presence } from '@/components/ui/Presence';
import { Segmented } from '@/components/ui/Segmented';
import type { FormAccount } from './shared/useFormContext';
import { useCurrencyLabel } from './shared/Figures';
import { InvestPage } from './shared/InvestPage';
import { Menu } from './shared/Menu';
import { countMonths, Months } from './shared/Months';
import { Pager, readSize } from './shared/Pager';
import { RecordDialogs, type Editing } from './shared/RecordDialogs';
import { RecordFilters } from './shared/RecordFilters';
import { foreign, fromDividend, groupByMonth, isFiltered, matchesRecord, pageOf, sumTrades, type ListedTrade } from './shared/records';
import styles from './shared/tabs.module.css';
import { TradeForm } from './shared/TradeForm';
import { useDownload } from './shared/useDownload';
import { usePortfolio, useRows, useSource } from './shared/useRows';
import { useToday } from './shared/useToday';
import { useRecordFilter } from './shared/useUrlState';
import { SelectedBar } from './trades/BatchDelete';
import { TradeDetail } from './trades/TradeDetail';
import { TradeHead, TradeRow } from './trades/TradeRow';
import { useSelected } from './trades/useSelected';

type Kind = 'all' | 'buy' | 'sell';
type Doing = Editing | { kind: 'buy' | 'sell' } | { kind: 'look'; trade: ListedTrade };
interface Sale { transactionId: string; realizedPL: number }
const asSales = (data: unknown) => { const entries = (data as { entries?: unknown } | null)?.entries; return Array.isArray(entries) ? entries as Sale[] : null; };
const NO_TRADES: readonly ListedTrade[] = [];

/** 全部的買賣，依月份分組，新的在前。 */
export default function StockTxClient() {
  const { t } = useT();
  const router = useRouter();
  const { canWrite, timezone } = useActiveLedger();
  const today = useToday(timezone);
  const trades = useRows<ListedTrade>('/api/stock-transactions'), portfolio = usePortfolio();
  const { params, set, filter, change } = useRecordFilter();
  const wanted = params.get('type');
  const kind: Kind = wanted === 'buy' || wanted === 'sell' ? wanted : 'all';
  const size = readSize(params.get('pageSize'));
  const [doing, setDoing] = useState<Doing | null>(null);
  const { busy, download } = useDownload();
  const list = useRef<HTMLDivElement>(null);

  const all = trades.value ?? NO_TRADES, stocks = portfolio.value?.stocks ?? [];
  const rows = useMemo(() => all.filter((trade) => (kind === 'all' || trade.type === kind) && matchesRecord(trade, filter)), [all, kind, filter]);
  const page = pageOf(rows, Number(params.get('page')), size);
  const months = useMemo(() => groupByMonth(page.rows, (trade) => trade.date), [page.rows]);
  const counts = useMemo(() => countMonths(rows), [rows]);
  const selected = useSelected(rows, JSON.stringify([kind, filter]));

  // 檢視者只能看，股利產生的只能從股利改。
  const looking = doing?.kind === 'look' ? doing.trade : null;
  const accounts = useRows<FormAccount>(looking?.account_id ? '/api/accounts' : null);
  const sales = useSource(looking?.type === 'sell' ? '/api/stock-realized-pl' : null, asSales);

  const open = (trade: ListedTrade) => {
    const stock = stocks.find(({ id }) => id === trade.stock_id);
    setDoing(canWrite && stock && !fromDividend(trade) ? { kind: 'edit', stock, item: { kind: 'trade', id: trade.id, date: trade.date, trade } } : { kind: 'look', trade });
  };
  const go = (next: number) => {
    set({ page: next > 1 ? String(next) : '' });
    list.current?.focus({ preventScroll: true });
    list.current?.scrollIntoView({ block: 'start' });
  };
  const clear = () => set({ q: '', stockId: '', dateFrom: '', dateTo: '', type: '', page: '' });
  const range = new URLSearchParams({ ...(filter.from && { dateFrom: filter.from }), ...(filter.to && { dateTo: filter.to }) }).toString();
  const icon = { strokeWidth: 1.75 };
  const held = stocks.some((stock) => stock.totalShares > 0);

  return (
    <InvestPage
      sources={[trades, portfolio]}
      actions={(
        <>
          {canWrite && <Button type="button" variant="outline" onClick={() => setDoing({ kind: 'buy' })}>{t('ui.invest.buy')}</Button>}
          <Menu
            title={t('ui.invest.more')} trigger={<IconButton label={t('ui.invest.more')} icon={<Ellipsis />} />}
            actions={[
              ...(canWrite && held ? [{ id: 'sell', label: t('ui.invest.sell'), icon: <TrendingDown {...icon} />, onPick: () => setDoing({ kind: 'sell' }) }] : []),
              ...(canWrite && selected.able.length ? [{ id: 'pick', label: t('ui.invest.trades.pick'), hint: t('ui.invest.trades.pickHint'), icon: <ListChecks {...icon} />, onPick: selected.start }] : []),
              { id: 'export', label: t('ui.invest.list.export'), hint: t(range ? 'ui.invest.list.exportRange' : 'ui.invest.list.exportAll'), icon: <Download {...icon} />, disabled: busy || !all.length, onPick: () => void download(`/api/stock-transactions/export${range && `?${range}`}`) },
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
                title={t('ui.invest.trades.empty')} hint={canWrite ? t('ui.invest.trades.emptyHint') : undefined}
                action={canWrite && (
                  <>
                    <Button type="button" onClick={() => setDoing({ kind: 'buy' })}>{t('ui.invest.firstBuy')}</Button>
                    <Link href="/settings/export" className={buttonVariants({ variant: 'outline' })}>{t('ui.invest.import')}</Link>
                  </>
                )}
              />
            </Card>
          ) : (
            <>
              <RecordFilters stocks={stocks} filter={filter} today={today} onChange={change}>
                <Segmented<Kind>
                  label={t('ui.invest.form.direction')} value={kind} onChange={(next) => set({ type: next === 'all' ? '' : next, page: '' })} className="max-tablet:w-full"
                  options={[{ value: 'all', label: t('ui.invest.list.all') }, { value: 'buy', label: t('features.stocks.common.buy') }, { value: 'sell', label: t('features.stocks.common.sell') }]}
                />
              </RecordFilters>
              {!rows.length ? (
                <Card><EmptyState compact title={t('ui.invest.list.noMatch')} action={<Button type="button" variant="outline" onClick={clear}>{t('ui.invest.list.clear')}</Button>} /></Card>
              ) : (
                <div ref={list} tabIndex={-1} className={`${styles.sections} scroll-mt-32 outline-none`} data-testid="trades">
                  <Sums trades={rows} filtered={kind !== 'all' || isFiltered(filter)} />
                  <Months
                    months={months} counts={counts} today={today} kind="trades" head={<TradeHead />} inset={selected.on}
                    row={(trade) => <TradeRow trade={trade} today={today} picking={selected.on} picked={selected.has(trade.id)} onPick={() => selected.toggle(trade.id)} onOpen={() => open(trade)} />}
                  />
                  <Pager page={page.page} pages={page.pages} size={size} total={rows.length} onPage={go} onSize={(next) => set({ pageSize: next === 50 ? '' : String(next), page: '' })} />
                </div>
              )}
            </>
          )}
          {selected.on && <SelectedBar selected={selected} />}
          <Presence>{(doing?.kind === 'buy' || doing?.kind === 'sell') && <TradeForm stocks={stocks} stockId={filter.stockId || undefined} type={doing.kind} onClose={() => setDoing(null)} />}</Presence>
          <Presence>{(doing?.kind === 'edit' || doing?.kind === 'remove') && <RecordDialogs doing={doing} stocks={stocks} onChange={setDoing} onDeleted={() => setTimeout(() => list.current?.focus(), 300)} />}</Presence>
          <Presence>{looking && (
            <TradeDetail
              trade={looking} canWrite={canWrite} onClose={() => setDoing(null)} account={accounts.value?.find(({ id }) => id === looking.account_id)?.name}
              profit={sales.value?.find((sale) => sale.transactionId === looking.id)?.realizedPL}
            />
          )}</Presence>
        </>
      )}
    </InvestPage>
  );
}

/** 目前條件一共買了、賣了多少，不是只有這一頁。 */
function Sums({ trades, filtered }: { trades: readonly ListedTrade[]; filtered: boolean }) {
  const { t } = useT();
  const label = useCurrencyLabel();
  return (
    <div className="grid gap-1" role="group" aria-label={t('ui.invest.trades.sums')} data-testid="trade-sums">
      {sumTrades(trades).map(({ currency, bought, sold, cost }) => (
        <dl key={currency} className={styles.sums}>
          {bought > 0 && <div><dt>{label('features.stocks.common.buy', currency)}</dt><dd><Money value={bought} currency={foreign(currency)} /></dd></div>}
          {sold > 0 && <div><dt>{label('features.stocks.common.sell', currency)}</dt><dd><Money value={sold} currency={foreign(currency)} /></dd></div>}
          {cost > 0 && <div><dt>{label('ui.invest.trades.cost', currency)}</dt><dd><Money value={cost} currency={foreign(currency)} /></dd></div>}
        </dl>
      ))}
      <p className="type-sub px-1 text-text2 tabular-nums">{t(filtered ? 'ui.invest.list.found' : 'ui.invest.list.total', { count: trades.length.toLocaleString('zh-TW') })}</p>
    </div>
  );
}
