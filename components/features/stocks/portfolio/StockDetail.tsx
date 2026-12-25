'use client';

import { CandlestickChart, CircleOff, CoinsIcon, Ellipsis, Pencil, RefreshCw, Trash2 } from 'lucide-react';
import { useT } from '@/components/i18n/I18nProvider';
import { localeTag } from '@/lib/i18n/localeTag';
import { Button, IconButton } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Change } from '@/components/ui/Change';
import { Money } from '@/components/ui/Money';
import { cn } from '@/lib/utils';
import { Fact, formatShares, Gain, StockTitle, useDayName } from '../shared/Figures';
import { Menu, type MenuAction } from '../shared/Menu';
import { dayGainOf, dividendOf, hasRate, isHeld, isPriced, profitOf, rateOf, realizedOf, shareOf, staleSince, totalRateOf, totalReturnOf, valueOf, type Holding } from '../shared/model';
import { investedIn } from '../shared/tradeMath';
import styles from './invest.module.css';
import { PriceChart } from './PriceChart';
import { RecordList, type RecordItem } from './RecordList';
import type { useRecords } from './useRecords';

export type StockAction = 'buy' | 'sell' | 'dividend' | 'refresh' | 'rename' | 'candles' | 'delist' | 'delete';

/** 記買進、記賣出和更多動作。電腦放在標題旁，手機固定在面板底部。 */
export function StockActions({ stock, busy, onAction }: { stock: Holding; busy: boolean; onAction: (action: StockAction) => void }) {
  const { t } = useT();
  const icon = { strokeWidth: 1.75 };
  const actions: (MenuAction | false)[] = [
    { id: 'dividend', label: t('ui.invest.dividend'), icon: <CoinsIcon {...icon} />, onPick: () => onAction('dividend') },
    !stock.delisted && { id: 'refresh', label: t('ui.invest.refresh'), icon: <RefreshCw {...icon} />, disabled: busy, onPick: () => onAction('refresh') },
    stock.market !== 'US' && { id: 'candles', label: t('ui.invest.candles'), icon: <CandlestickChart {...icon} />, onPick: () => onAction('candles') },
    { id: 'rename', label: t('ui.invest.rename'), icon: <Pencil {...icon} />, onPick: () => onAction('rename') },
    { id: 'delist', label: t(stock.delisted ? 'ui.invest.relist' : 'ui.invest.delist'), icon: <CircleOff {...icon} />, onPick: () => onAction('delist') },
    { id: 'delete', label: t('ui.invest.deleteStock'), icon: <Trash2 {...icon} />, danger: true, onPick: () => onAction('delete') },
  ];
  return (
    <>
      <Button type="button" variant="outline" onClick={() => onAction('buy')}>{t('ui.invest.buy')}</Button>
      {isHeld(stock) && <Button type="button" variant="outline" onClick={() => onAction('sell')}>{t('ui.invest.sell')}</Button>}
      <Menu title={t('ui.invest.more')} trigger={<IconButton label={t('ui.invest.more')} icon={<Ellipsis />} className="grow-0" />} actions={actions.filter((action): action is MenuAction => action !== false)} />
    </>
  );
}

function Facts({ stock, stocks, source, portfolioValue, today, dateOf }: { stock: Holding; stocks: readonly Holding[]; source: ReturnType<typeof useRecords>; portfolioValue: number | null; today: string; dateOf: (ms: number) => string }) {
  const { t, locale } = useT();
  const dayName = useDayName(today);
  const currency = stock.currency === 'TWD' ? undefined : stock.currency;
  const held = isHeld(stock), priced = isPriced(stock), rated = hasRate(stock);
  const stale = staleSince(stock, stocks, today, dateOf);
  const value = valueOf(stock), total = totalReturnOf(stock);
  const trades = source.records?.trades ?? [];
  const rate = totalRateOf(stock, investedIn(trades)), share = shareOf(stock, portfolioValue);
  const sold = trades.some((trade) => trade.type === 'sell') || stock.realizedPL !== 0;
  const months = stock.dividendMonths ?? [];
  const month = (value: number) => new Intl.DateTimeFormat(localeTag(locale), { month: 'short', timeZone: 'UTC' }).format(new Date(Date.UTC(2000, value - 1, 1)));
  return (
    <div className={styles.factsBox}><dl className={styles.facts} data-testid="stock-facts">
      {held && <Fact label={t('features.stocks.common.shares')}>{formatShares(stock.totalShares)}</Fact>}
      {held && <Fact label={t('ui.invest.average')}><Money value={stock.avgCost} format="price" currency={currency} /></Fact>}
      <Fact label={t('ui.invest.price')} note={!priced ? undefined : stale ? <span className={stock.delisted ? undefined : 'text-warn'}>{t('ui.invest.priceOf', { day: dayName(stale) })}</span> : <><Change value={stock.dayChange} percent={stock.dayChangePercent} format="price" />{stock.dayChangePercent != null && stock.quoteDate && ` ${dayName(stock.quoteDate)}`}</>}>
        {priced ? <Money value={stock.currentPrice} format="price" currency={currency} /> : <span className="type-body text-warn">{t('ui.invest.noPrice')}</span>}
      </Fact>
      {held && <Fact label={t('ui.invest.marketValue')} note={currency && priced && (rated ? <>{t('ui.invest.aboutTwd')} <Money value={value} symbol /></> : <span className="text-warn">{t('ui.invest.noRate')}</span>)}><Money value={priced ? stock.marketValue : null} currency={currency} /></Fact>}
      {held && !stock.delisted && stock.dayGainTwd !== undefined && <Fact label={t('ui.invest.dayGain', { day: dayName(stock.quoteDate) || t('ui.invest.today') })}><Gain value={dayGainOf(stock)} /></Fact>}
      {sold && <Fact label={t('ui.invest.realized')} note={currency && <Gain value={stock.realizedPL} currency={currency} />}><Gain value={realizedOf(stock)} /></Fact>}
      <Fact label={t('ui.invest.dividends')} note={months.length > 0 && t('ui.invest.dividendMonths', { months: months.map(month).join('、') })}><Money value={dividendOf(stock)} /></Fact>
      <Fact label={t('ui.invest.totalReturn')}><Gain value={total} /></Fact>
      <Fact label={t('ui.invest.totalRate')}>{source.records || source.error ? <Change percent={rate} /> : '—'}</Fact>
      {held && <Fact label={t('ui.invest.share')}>{share !== null ? `${share.toFixed(1)}%` : '—'}</Fact>}
    </dl></div>
  );
}

/** 一檔股票：我賺賠多少、走勢、各項數字與紀錄。電腦在右邊，手機與平板在面板裡。 */
export function StockDetail({ stock, stocks, source, portfolioValue, today, dateOf, actions, plain, onEdit, onDividend }: {
  stock: Holding; stocks: readonly Holding[]; source: ReturnType<typeof useRecords>; portfolioValue: number | null; today: string; dateOf: (ms: number) => string;
  /** 電腦版標題右邊的按鈕。 */
  actions?: React.ReactNode;
  /** 放在面板裡，標題和按鈕由面板負責。 */
  plain?: boolean;
  onEdit?: (item: RecordItem) => void; onDividend?: () => void;
}) {
  const { t } = useT();
  const currency = stock.currency === 'TWD' ? undefined : stock.currency;
  const held = isHeld(stock), priced = isPriced(stock), rated = hasRate(stock);
  const book = profitOf(stock);
  const body = (
    <>
      {!plain && <div className="flex flex-wrap items-center gap-x-2 gap-y-2"><StockTitle stock={stock} className="flex-1 basis-40" />{actions}</div>}
      {held ? (
        <>
          <p className="type-sub mt-1 text-text2">{t('ui.invest.myBook')}</p>
          <p className="flex flex-wrap items-center gap-x-3">
            {priced && !rated ? <Gain value={stock.estimatedProfit} currency={currency} className="type-amount-large" /> : <Gain value={book} className="type-amount-large" />}
            {priced && <Change percent={rateOf(stock)} tag />}
          </p>
          {currency && book !== null && <p className="type-sub text-text2">{t('ui.invest.aboutTwd')} · <Gain plain value={stock.estimatedProfit} currency={currency} /></p>}
          {!priced && <p className="type-sub text-warn">{t(stock.delisted ? 'ui.invest.noPriceDelisted' : 'ui.invest.noPriceHint')}</p>}
          {priced && !rated && <p className="type-sub text-warn">{t('ui.invest.noRateHint', { currency: stock.currency })}</p>}
        </>
      ) : <p className="type-body mt-1 text-text2">{t('ui.invest.notHeld')}</p>}
      <div className="mt-3 mb-4"><PriceChart key={stock.id} stock={stock} trades={source.records?.trades ?? null} today={today} /></div>
      <Facts {...{ stock, stocks, source, portfolioValue, today, dateOf }} />
      {held && priced && (
        <p className="type-body mt-4 flex flex-wrap items-baseline gap-x-2 rounded-control bg-surface2 px-4 py-2.5 forced-colors:border" data-testid="sell-now">
          <span className="text-text2">{t('ui.invest.net')}</span>
          <Money value={stock.estimatedNet} currency={currency} className="type-amount-row" />
          {stock.estSellFee + stock.estSellTax > 0 && <span className="type-sub text-text2">{t('ui.invest.netFee')} <Money value={stock.estSellFee} currency={currency} />{t('ui.invest.netTax')} <Money value={stock.estSellTax} currency={currency} /></span>}
        </p>
      )}
      {stock.note && <p className="type-body mt-4 [overflow-wrap:anywhere] whitespace-pre-line text-text2">{stock.note}</p>}
    </>
  );
  return (
    <>
      {plain ? <div data-testid="stock-detail">{body}</div> : <Card className="desktop:px-6" data-testid="stock-detail">{body}</Card>}
      <div className={cn(plain && '-mx-5 mt-5 border-t border-line')}><RecordList key={stock.id} stock={stock} source={source} onEdit={onEdit} onDividend={onDividend} /></div>
    </>
  );
}
