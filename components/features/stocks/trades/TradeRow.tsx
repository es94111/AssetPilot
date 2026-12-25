'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { Money } from '@/components/ui/Money';
import { formatShares } from '../shared/Figures';
import { shortDay } from '../shared/Months';
import { foreign, fromDividend, nameOf, tradeTotal, type ListedTrade } from '../shared/records';
import styles from '../shared/tabs.module.css';

export function TradeHead() {
  const { t } = useT();
  return (
    <>
      <span>{t('ui.invest.list.date')}</span><span>{t('ui.invest.list.stock')}</span><span>{t('ui.invest.trades.what')}</span>
      <span data-end="">{t('ui.invest.form.price')}</span><span data-end="">{t('ui.invest.trades.cost')}</span><span data-end="">{t('ui.invest.trades.total')}</span>
    </>
  );
}

/** 買賣的一列。買賣用文字分辨，不用紅綠，顏色只留給賺賠。 */
export function TradeRow({ trade, today, picking, picked, onPick, onOpen }: {
  trade: ListedTrade; today: string;
  /** 正在選取。 */
  picking: boolean; picked: boolean; onPick: () => void; onOpen: () => void;
}) {
  const { t } = useT();
  const price = Number(trade.price), currency = foreign(trade.currency), gift = fromDividend(trade);
  const what = t(trade.type === 'sell' ? 'ui.invest.record.sell' : 'ui.invest.record.buy', { count: formatShares(Number(trade.shares)) });
  const cost = Number(trade.fee ?? 0) + Number(trade.tax ?? 0);
  return (
    <div className={styles.line}>
      {picking && (
        <label className={styles.pick} title={gift ? t('ui.invest.trades.fromDividendHint') : undefined}>
          <input type="checkbox" data-ui="" checked={picked} disabled={gift} onChange={onPick} aria-label={t('ui.invest.trades.pickOne', { name: `${shortDay(trade.date, today)} ${nameOf(trade)} ${what}` })} />
        </label>
      )}
      <button type="button" className={styles.row} data-trade={trade.id} onClick={onOpen}>
        <span className={styles.name}>{nameOf(trade)}{trade.stock_name && trade.stock_name !== trade.symbol && <> <span className={styles.symbol}>{trade.symbol}</span></>}</span>
        <span className={styles.meta}>
          <span data-first="">{shortDay(trade.date, today)}</span>
          <span data-strong="">{what}{Number(trade.day_trade) === 1 && <span className="whitespace-nowrap">・{t('features.stocks.transactions.dayTradeBadge')}</span>}{gift && <span className="whitespace-nowrap">・{t('ui.invest.trades.fromDividend')}</span>}</span>
          {price > 0 ? <span data-end=""><span className={styles.narrow}>{t('ui.invest.each')} <Money value={price} format="price" currency={currency} /></span><span className={styles.wide}><Money value={price} format="price" currency={currency} /></span></span> : <span className={styles.wide} data-end="">—</span>}
          <span className={styles.wide} data-end="">{cost > 0 ? <Money value={cost} currency={currency} /> : '—'}</span>
        </span>
        <span className={styles.amount}>{price === 0 ? t('ui.invest.form.stockDividend') : <Money value={tradeTotal(trade)} currency={currency} />}</span>
      </button>
    </div>
  );
}
