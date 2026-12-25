'use client';

import { ArrowDownWideNarrow, ArrowUpNarrowWide, ChevronDown, Plus } from 'lucide-react';
import { useMemo, useState, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, IconButton } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Change } from '@/components/ui/Change';
import { EmptyState } from '@/components/ui/EmptyState';
import { Money } from '@/components/ui/Money';
import { cn } from '@/lib/utils';
import { formatShares, Gain, StockTags, useDayName } from '../shared/Figures';
import { Menu } from '../shared/Menu';
import { hasRate, isHeld, isPriced, known, parseSort, profitOf, realizedOf, rateOf, sortHoldings, SORTS, staleSince, valueOf, writeSort, type Holding, type Sort } from '../shared/model';
import styles from './invest.module.css';

const STORE = 'assetpilot.invest.sort';
function useSort() {
  const [sort, setSort] = useState<Sort>(() => { try { return parseSort(localStorage.getItem(STORE)); } catch { return parseSort(null); } });
  const change = (next: Sort) => {
    setSort(next);
    try { localStorage.setItem(STORE, writeSort(next)); } catch { /* 不能存的時候，這次仍然照選的排 */ }
  };
  return [sort, change] as const;
}

const Hidden = ({ children }: { children: ReactNode }) => <span className="sr-only">{children}</span>;

function HoldingRow({ stock, selected, stale, dayDate, today, onOpen }: { stock: Holding; selected: boolean; stale: string | null; dayDate: string | null; today: string; onOpen: () => void }) {
  const { t } = useT();
  const dayName = useDayName(today);
  const currency = stock.currency === 'TWD' ? undefined : stock.currency;
  const priced = isPriced(stock);
  const otherDay = !stale && known(stock.dayChangePercent) && stock.quoteDate && dayDate && stock.quoteDate !== dayDate ? dayName(stock.quoteDate) : '';
  return (
    <button type="button" data-stock={stock.symbol} aria-pressed={selected || undefined} onClick={onOpen} className={cn(styles.row, selected && styles.selected)}>
      <span className={styles.name}>
        <span className="type-row font-semibold">{stock.name || stock.symbol}</span>
        <span className="type-sub text-text2 tabular-nums"><span className="whitespace-nowrap">{stock.symbol}</span> · <span className="whitespace-nowrap">{t('features.stocks.portfolio.shareUnit', { count: formatShares(stock.totalShares) })}</span>{stock.delisted && <StockTags stock={{ ...stock, market: 'TW', stockType: 'stock' }} className="ms-1.5" />}</span>
      </span>
      <span className={styles.price}>
        <Hidden>{t('ui.invest.price')}</Hidden>
        {priced ? (
          <>
            <Money value={stock.currentPrice} format="price" currency={currency} className="type-amount-row font-medium" />
            {stale && !stock.delisted ? <span className="type-sub text-warn">{t('ui.invest.priceOf', { day: dayName(stale) })}</span> : (
              <span className="type-sub"><Hidden>{t('ui.invest.dayChange')}</Hidden><Change percent={stock.dayChangePercent} />{otherDay && <span className="ms-1 text-text2">{otherDay}</span>}</span>
            )}
          </>
        ) : <span className="type-sub text-warn">{t('ui.invest.noPrice')}</span>}
      </span>
      <span className={styles.value}><Hidden>{t('ui.invest.marketValue')}</Hidden>{priced && !hasRate(stock) ? <span className="type-sub text-warn">{t('ui.invest.noRate')}</span> : <Money value={valueOf(stock)} className="type-amount-row" />}</span>
      <span className={styles.profit}>
        <Hidden>{t('ui.invest.book')}</Hidden>
        {priced && !hasRate(stock) ? <Gain value={stock.estimatedProfit} currency={currency} className="type-amount-row" /> : <Gain value={profitOf(stock)} className="type-amount-row" />}
        {priced && <Change percent={rateOf(stock)} className="type-sub" />}
      </span>
    </button>
  );
}

export function HoldingList({ stocks, selectedId, dayDate, today, dateOf, onOpen, onBuy, onAdd }: {
  stocks: readonly Holding[]; selectedId: string | null; dayDate: string | null; today: string; dateOf: (ms: number) => string;
  onOpen: (id: string) => void;
  /** 檢視者沒有。 */
  onBuy?: () => void; onAdd?: () => void;
}) {
  const { t } = useT();
  const dayName = useDayName(today);
  const [sort, setSort] = useSort();
  const held = useMemo(() => sortHoldings(stocks.filter(isHeld), sort), [stocks, sort]);
  const idle = useMemo(() => sortHoldings(stocks.filter((stock) => !isHeld(stock)), { key: 'name', reverse: false }), [stocks]);
  const Icon = sort.reverse !== (sort.key === 'name') ? ArrowUpNarrowWide : ArrowDownWideNarrow;
  const order = t(sort.key === 'name' ? (sort.reverse ? 'ui.invest.sort.za' : 'ui.invest.sort.az') : sort.reverse ? 'ui.invest.sort.up' : 'ui.invest.sort.down');
  const day = dayDate ? dayName(dayDate) : t('ui.invest.dayChange');

  return (
    <Card padded={false} className={styles.list} aria-labelledby="holdings-title">
      <header className="flex min-h-14 flex-wrap items-center gap-x-1 ps-4 pe-2 tablet:ps-5">
        <h2 id="holdings-title" tabIndex={-1} className="type-section min-w-0 flex-1 basis-32 outline-none">{t('ui.invest.holdings')} <span className="type-body font-medium text-text2">{t('ui.invest.count', { count: held.length })}</span></h2>
        {held.length > 1 && (
          <Menu
            title={t('ui.invest.sort.title')}
            trigger={<Button type="button" variant="ghost" className="px-2" aria-label={t('ui.invest.sort.now', { name: t(`ui.invest.sort.${sort.key}`), order })}><Icon aria-hidden="true" strokeWidth={1.75} />{t(`ui.invest.sort.${sort.key}`)}</Button>}
            actions={SORTS.map((key) => ({
              id: key, label: t(`ui.invest.sort.${key}`), selected: key === sort.key,
              hint: key === sort.key ? t('ui.invest.sort.again', { order }) : undefined, onPick: () => setSort({ key, reverse: key === sort.key ? !sort.reverse : false }),
            }))}
          />
        )}
        {onBuy && onAdd && (
          <Menu
            title={t('ui.invest.add')} trigger={<IconButton label={t('ui.invest.add')} icon={<Plus strokeWidth={1.75} />} />}
            actions={[{ id: 'buy', label: t('ui.invest.buy'), onPick: onBuy }, { id: 'stock', label: t('ui.invest.addStock'), hint: t('ui.invest.addStockHint'), onPick: onAdd }]}
          />
        )}
      </header>
      {held.length > 0 ? (
        <>
          <div aria-hidden="true" className={cn('type-tiny text-text2', styles.head)}>
            <span>{t('ui.invest.sort.name')}</span><span>{t('ui.invest.priceDay', { day })}</span><span className={styles.valueHead}>{t('ui.invest.marketValue')}</span><span>{t('ui.invest.book')}</span>
          </div>
          <ul className={styles.rows}>
            {held.map((stock) => (
              <li key={stock.id}><HoldingRow stock={stock} selected={stock.id === selectedId} stale={staleSince(stock, stocks, today, dateOf)} dayDate={dayDate} today={today} onOpen={() => onOpen(stock.id)} /></li>
            ))}
          </ul>
        </>
      ) : <EmptyState compact title={t('ui.invest.noneHeld')} action={onBuy && <Button type="button" variant="outline" onClick={onBuy}>{t('ui.invest.buy')}</Button>} />}
      {idle.length > 0 && (
        <details open={held.length === 0 || undefined} className="group border-t border-line">
          <summary className="type-body flex min-h-12 cursor-pointer list-none items-center gap-2 px-4 text-text2 hover:bg-surface2/60 focus-visible:-outline-offset-2 tablet:px-5 [&::-webkit-details-marker]:hidden">
            <span className="flex-1">{t('ui.invest.idle', { count: idle.length })}</span>
            <ChevronDown aria-hidden="true" className="size-4 transition-transform duration-[var(--m-expand)] group-open:rotate-180" />
          </summary>
          <ul className="border-t border-line">
            {idle.map((stock) => (
              <li key={stock.id}>
                <button type="button" data-stock={stock.symbol} aria-pressed={stock.id === selectedId || undefined} onClick={() => onOpen(stock.id)} className={cn('ui-row flex min-h-14 w-full flex-wrap items-center justify-end gap-x-3 px-4 py-2 text-start hover:bg-surface2/60 focus-visible:-outline-offset-2 tablet:px-5', stock.id === selectedId && styles.selected)}>
                  <span className="min-w-0 flex-1 basis-32 [overflow-wrap:anywhere]"><span className="type-row block">{stock.name || stock.symbol}</span><span className="type-sub text-text2">{stock.symbol} <StockTags stock={stock} /></span></span>
                  <span className="text-end"><span className="type-sub block text-text2">{t('ui.invest.realized')}</span><Gain value={realizedOf(stock)} className="type-body font-semibold" /></span>
                </button>
              </li>
            ))}
          </ul>
        </details>
      )}
    </Card>
  );
}
