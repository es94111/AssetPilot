'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Money } from '@/components/ui/Money';
import { getActiveLedgerId } from '@/lib/clientApi';
import type { RecordItem } from '../portfolio/RecordList';
import { DeleteDialog } from './DeleteDialog';
import { DividendForm } from './DividendForm';
import { formatShares } from './Figures';
import { ledgerApi } from './ledgerApi';
import type { Holding } from './model';
import { stockName, foreign, tradeTotal } from './records';
import { removeDividend, removeTrade } from './removeRecord';
import { TradeForm } from './TradeForm';

export interface Editing { kind: 'edit' | 'remove'; stock: Holding; item: RecordItem }

/** 修改一筆買賣或股利，以及刪除前的確認。個股、交易與股利三頁共用。 */
export function RecordDialogs({ doing, stocks, onChange, onDeleted }: {
  doing: Editing; stocks: readonly Holding[]; onChange: (doing: Editing | null) => void;
  /** 刪好之後，焦點要移到哪裡由頁面決定。 */
  onDeleted?: () => void;
}) {
  const { t } = useT();
  const [api] = useState(() => ledgerApi(getActiveLedgerId())); // 打開時就固定是哪一本
  const { stock, item } = doing, name = stockName(stock), currency = foreign(stock.currency);
  const close = () => onChange(null), remove = () => onChange({ ...doing, kind: 'remove' });
  if (doing.kind === 'edit') {
    return item.kind === 'trade' ? <TradeForm stocks={stocks} trade={item.trade} onClose={close} onDelete={remove} /> : <DividendForm stock={stock} dividend={item.dividend} onClose={close} onDelete={remove} />;
  }
  const shared = { title: t('ui.invest.del.record'), detail: item.date.replaceAll('-', '/'), onClose: close, onDeleted: () => { close(); onDeleted?.(); } };
  const changed = t('ui.invest.del.changed');
  if (item.kind === 'trade') {
    const { trade } = item;
    const title = t(trade.type === 'sell' ? 'ui.invest.record.sell' : 'ui.invest.record.buy', { count: formatShares(Number(trade.shares)) });
    return (
      <DeleteDialog
        {...shared} name={`${name} ${title}`} amount={<Money value={tradeTotal(trade)} currency={currency} />}
        effects={[t('ui.invest.del.trade')]} done={t('ui.tx.del.done', { name: title })} run={() => removeTrade(api, trade, changed)}
      />
    );
  }
  const { dividend } = item, shares = Number(dividend.stock_dividend_shares ?? 0), cash = Number(dividend.cash_dividend ?? 0);
  const effects = [
    cash > 0 && dividend.account_id && t('ui.invest.del.dividendCash'),
    (shares > 0 || Number(dividend.reinvest) === 1) && t('ui.invest.del.dividendShares'),
  ].filter((effect): effect is string => Boolean(effect));
  return (
    <DeleteDialog
      {...shared} name={`${name} ${t('ui.invest.record.dividend')}`}
      amount={cash > 0 ? <Money value={cash} currency={currency} /> : t('ui.invest.record.stockDividend', { count: formatShares(shares) })}
      effects={effects} done={t('ui.tx.del.done', { name: t('ui.invest.record.dividend') })} run={() => removeDividend(api, dividend, changed)}
    />
  );
}
