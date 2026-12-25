'use client';

import Link from 'next/link';
import { useMemo, useRef } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, buttonVariants } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Change } from '@/components/ui/Change';
import { Chip } from '@/components/ui/Chip';
import { EmptyState } from '@/components/ui/EmptyState';
import { Money } from '@/components/ui/Money';
import { Row } from '@/components/ui/Row';
import { Segmented } from '@/components/ui/Segmented';
import { asSales, groupSales, totalOf, withRates, type Sale, type SaleGroup, type SaleTotal } from './realized/sales';
import { formatShares, Gain } from './shared/Figures';
import { InvestPage } from './shared/InvestPage';
import { shortDay } from './shared/Months';
import { Pager, readSize } from './shared/Pager';
import { RecordFilters } from './shared/RecordFilters';
import { foreign, matchesStock, pageOf } from './shared/records';
import styles from './shared/tabs.module.css';
import { usePortfolio, useSource } from './shared/useRows';
import { useToday } from './shared/useToday';
import { useRecordFilter } from './shared/useUrlState';

type By = 'stock' | 'year' | 'sale';
const NONE: readonly Sale[] = [];
const nameOf = (sale: Sale) => sale.name || sale.symbol;
const stockHref = (id: string) => `/stocks/portfolio?stock=${encodeURIComponent(id)}`;

/** 台幣金額。沒有匯率時寫原幣。 */
function Amount({ total, fit }: { total: SaleTotal; /** 放不下時縮小，大數字用。 */ fit?: boolean }) {
  return total.profit === null && total.own ? <Gain value={total.own.value} currency={foreign(total.own.currency)} fit={fit} /> : <Gain value={total.profit} fit={fit} />;
}

/** 已賣出損益：依個股、依年份，或一筆一筆看。 */
export default function RealizedClient() {
  const { t } = useT();
  const { canWrite, timezone } = useActiveLedger();
  const today = useToday(timezone);
  const source = useSource('/api/stock-realized-pl', asSales), portfolio = usePortfolio();
  const { params, set, filter, change } = useRecordFilter();
  const list = useRef<HTMLDivElement>(null);

  const stocks = portfolio.value?.stocks ?? [];
  const all = useMemo(() => (source.value && portfolio.value ? withRates(source.value, portfolio.value.stocks) : NONE), [source.value, portfolio.value]);
  const wanted = params.get('by'), by: By = wanted === 'year' || wanted === 'sale' ? wanted : 'stock';
  const years = useMemo(() => [...new Set(all.map((sale) => sale.sellDate.slice(0, 4)))].sort().reverse(), [all]);
  const chosen = params.get('year') ?? '', year = by !== 'year' && years.includes(chosen) ? chosen : '';
  const matched = useMemo(() => all.filter((sale) => (!filter.stockId || sale.stockId === filter.stockId) && matchesStock(filter.keyword, sale.name, sale.symbol)), [all, filter]);
  const sales = useMemo(() => (year ? matched.filter((sale) => sale.sellDate.startsWith(year)) : matched), [matched, year]);
  const total = useMemo(() => totalOf(sales), [sales]);
  const thisYear = today.slice(0, 4), current = useMemo(() => totalOf(matched.filter((sale) => sale.sellDate.startsWith(thisYear))), [matched, thisYear]);
  const size = readSize(params.get('pageSize')), page = pageOf(sales, Number(params.get('page')), size);
  const go = (next: number) => { set({ page: next > 1 ? String(next) : '' }); list.current?.focus({ preventScroll: true }); list.current?.scrollIntoView({ block: 'start' }); };

  const sold = (group: SaleGroup) => t('ui.invest.sold.times', { count: group.sales.length.toLocaleString('zh-TW') });
  return (
    <InvestPage sources={[source, portfolio]}>
      {() => !all.length ? <Card><EmptyState title={t('ui.invest.sold.empty')} hint={canWrite ? t('ui.invest.sold.emptyHint') : undefined} action={canWrite ? <Link href="/stocks/portfolio" className={buttonVariants({ variant: 'outline' })}>{t('ui.invest.div.toHoldings')}</Link> : undefined} /></Card> : (
        <>
          <section aria-label={t('ui.invest.realized')} data-testid="realized-summary">
            <p className="type-body font-medium text-text2">{year ? t('ui.invest.sold.inYear', { year }) : t('ui.invest.realized')}</p>
            <p className={styles.hero}><Amount total={total} fit /></p>
            <p className="type-body flex flex-wrap items-center gap-x-3 text-text2">{total.rate !== null && <Change percent={total.rate} tag />}{t('ui.invest.sold.hint')}</p>
            <dl className={`${styles.sums} mt-2 px-0!`}>
              {year !== thisYear && <div><dt>{t('ui.invest.sold.thisYear')}</dt><dd><Amount total={current} /></dd></div>}
              <div><dt>{t('ui.invest.sold.count')}</dt><dd>{t('ui.invest.record.count', { count: total.count.toLocaleString('zh-TW') })}</dd></div>
            </dl>
            {total.missing.length > 0 && <p className="type-sub mt-1 text-warn">{t('ui.invest.sold.noRate', { currency: total.missing.join('、') })}</p>}
          </section>
          <div className="grid gap-3">
            <RecordFilters stocks={stocks} filter={filter} today={today} dates={false} onChange={change}>
              <Segmented<By>
                label={t('ui.invest.sold.by')} value={by} onChange={(next) => set({ by: next === 'stock' ? '' : next, page: '', ...(next === 'year' && { year: '' }) })} className="max-tablet:w-full"
                options={[{ value: 'stock', label: t('ui.invest.sold.byStock') }, { value: 'year', label: t('ui.invest.sold.byYear') }, { value: 'sale', label: t('ui.invest.sold.bySale') }]}
              />
            </RecordFilters>
            {by !== 'year' && years.length > 1 && (
              <div className="flex flex-wrap gap-2" role="group" aria-label={t('ui.invest.sold.years')}>
                {years.map((value) => <Chip key={value} selected={value === year} onClick={() => set({ year: value === year ? '' : value, page: '' })}>{t('ui.invest.list.year', { year: value })}</Chip>)}
              </div>
            )}
          </div>
          <div ref={list} tabIndex={-1} className={`${styles.sections} scroll-mt-32 outline-none`} data-testid="sales">
            {!sales.length ? (
              <Card><EmptyState compact title={t('ui.invest.list.noMatch')} action={<Button type="button" variant="outline" onClick={() => set({ q: '', stockId: '', year: '', page: '' })}>{t('ui.invest.list.clear')}</Button>} /></Card>
            ) : by === 'sale' ? (
              <>
                <Card padded={false} className={`${styles.list} ${styles.sales}`}>
                  <SaleHead />
                  <ul className={styles.rows}>{page.rows.map((sale) => <li key={sale.transactionId}><SaleRow sale={sale} today={today} /></li>)}</ul>
                </Card>
                <Pager page={page.page} pages={page.pages} size={size} total={sales.length} onPage={go} onSize={(next) => set({ pageSize: next === 50 ? '' : String(next), page: '' })} />
              </>
            ) : (
              <Card padded={false}>
                <ul className="ui-pairs">
                  {groupSales(sales, by).map((group) => (
                    <li key={group.id} data-group={by === 'stock' ? group.sales[0].symbol : group.id}>
                      {by === 'stock'
                        ? <Row title={nameOf(group.sales[0])} detail={`${group.sales[0].symbol}・${sold(group)}`} amount={<Amount total={group.total} />} amountDetail={group.total.rate !== null && <Change percent={group.total.rate} />} href={stockHref(group.id)} />
                        : <Row title={t('ui.invest.list.year', { year: group.id })} detail={sold(group)} amount={<Amount total={group.total} />} amountDetail={group.total.rate !== null && <Change percent={group.total.rate} />} onClick={() => set({ by: '', year: group.id, page: '' })} />}
                    </li>
                  ))}
                </ul>
              </Card>
            )}
          </div>
        </>
      )}
    </InvestPage>
  );
}

function SaleHead() {
  const { t } = useT();
  return (
    <div className={styles.head} aria-hidden="true">
      <span>{t('ui.invest.list.date')}</span><span>{t('ui.invest.list.stock')}</span><span data-end="">{t('features.stocks.common.shares')}</span><span data-end="">{t('ui.invest.sold.price')}</span>
      <span data-end="">{t('ui.invest.average')}</span><span data-end="">{t('ui.invest.trades.cost')}</span><span data-end="">{t('ui.invest.realized')}</span>
    </div>
  );
}

function SaleRow({ sale, today }: { sale: Sale; today: string }) {
  const { t } = useT();
  const currency = foreign(sale.currency), total = totalOf([sale]);
  return (
    <div className={styles.line} data-sale={sale.transactionId}>
      <Link href={stockHref(sale.stockId)} className={styles.row}>
        <span className={styles.name}>{nameOf(sale)}{sale.name && sale.name !== sale.symbol && <> <span className={styles.symbol}>{sale.symbol}</span></>}</span>
        <span className={styles.meta}>
          <span data-first="">{shortDay(sale.sellDate, today)}</span>
          <span data-end="" data-strong="">{t('features.stocks.portfolio.shareUnit', { count: formatShares(sale.shares) })}</span>
          <span data-end=""><span className={styles.narrow}>{t('ui.invest.each')} <Money value={sale.sellPrice} format="price" currency={currency} />{t('ui.invest.sold.itsCost')} <Money value={sale.costPrice} format="price" currency={currency} /></span><span className={styles.wide}><Money value={sale.sellPrice} format="price" currency={currency} /></span></span>
          <span className={styles.wide} data-end=""><Money value={sale.costPrice} format="price" currency={currency} /></span>
          <span data-end=""><span className={styles.narrow}>{t('ui.invest.trades.cost')} </span><Money value={sale.feeAndTax} currency={currency} /></span>
        </span>
        <span className={styles.amount}>
          <Amount total={total} />
          {total.rate !== null && <span className={styles.note}><Change percent={sale.returnRate} /></span>}
        </span>
      </Link>
    </div>
  );
}
