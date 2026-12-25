'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { Money } from '@/components/ui/Money';
import { cn } from '@/lib/utils';
import { formatShares } from '../shared/Figures';
import { shortDay } from '../shared/Months';
import { foreign, nameOf, type ListedDividend } from '../shared/records';
import styles from '../shared/tabs.module.css';

export function DividendHead() {
  const { t } = useT();
  return <><span>{t('ui.invest.list.date')}</span><span>{t('ui.invest.list.stock')}</span><span>{t('ui.invest.div.what')}</span><span data-end="">{t('ui.invest.list.amount')}</span></>;
}

/** 股利的一列。還沒到發放日的寫「等入帳」。 */
export function DividendRow({ dividend, today, onOpen }: { dividend: ListedDividend; today: string; /** 檢視者沒有，列就不能按。 */ onOpen?: () => void }) {
  const { t } = useT();
  const cash = Number(dividend.cash_dividend ?? 0), shares = Number(dividend.stock_dividend_shares ?? 0), currency = foreign(dividend.currency);
  const waiting = dividend.date > today, gift = t('ui.invest.record.stockDividend', { count: formatShares(shares) });
  const bought = Number(dividend.reinvest_shares ?? 0), price = Number(dividend.reinvest_price ?? 0);
  const what = [cash > 0 && t('ui.invest.record.dividend'), shares > 0 && gift, Number(dividend.reinvest) === 1 && t('ui.invest.record.reinvested', { count: formatShares(bought) })].filter(Boolean).join('・');
  const note = dividend.note?.trim();
  const body = (
    <>
      <span className={styles.name}>{nameOf(dividend)}{dividend.stock_name && dividend.stock_name !== dividend.symbol && <> <span className={styles.symbol}>{dividend.symbol}</span></>}</span>
      <span className={styles.meta}><span data-first="">{shortDay(dividend.date, today)}</span><span>{what}{Number(dividend.reinvest) === 1 && price > 0 && <>，{t('ui.invest.each')} <Money value={price} format="price" currency={currency} /></>}{note && `・${note}`}</span></span>
      <span className={styles.amount}>
        {cash > 0 ? <Money value={cash} kind="income" currency={currency} className={cn(waiting && 'text-text2')} /> : gift}
        {waiting && <span className={styles.note}>{t('ui.invest.div.waiting')}</span>}
      </span>
    </>
  );
  return (
    <div className={styles.line} data-dividend={dividend.id}>
      {onOpen ? <button type="button" className={styles.row} onClick={onOpen}>{body}</button> : <div className={styles.row}>{body}</div>}
    </div>
  );
}
