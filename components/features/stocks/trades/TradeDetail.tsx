'use client';

import Link from 'next/link';
import { useT } from '@/components/i18n/I18nProvider';
import { buttonVariants } from '@/components/ui/button';
import { Money } from '@/components/ui/Money';
import { Sheet } from '@/components/ui/Sheet';
import { formatShares, Gain } from '../shared/Figures';
import { PreviewLine } from '../shared/FormParts';
import { foreign, fromDividend, nameOf, tradeTotal, type ListedTrade } from '../shared/records';
import { amountOf } from '../shared/tradeMath';

/** 只能看的明細：檢視者，或股利產生的買進。profit 是這次賣出賺賠多少，不知道時不寫。 */
export function TradeDetail({ trade, account, profit, canWrite, onClose }: { trade: ListedTrade; account?: string; profit?: number; canWrite: boolean; onClose: () => void }) {
  const { t } = useT();
  const currency = foreign(trade.currency), sell = trade.type === 'sell', gift = fromDividend(trade), price = Number(trade.price);
  return (
    <Sheet
      open onOpenChange={(open) => { if (!open) onClose(); }} title={t(sell ? 'ui.invest.record.sell' : 'ui.invest.record.buy', { count: formatShares(Number(trade.shares)) })}
      description={`${nameOf(trade)} ${trade.symbol ?? ''}`}
      footer={gift && canWrite ? <Link href={`/stocks/dividends?stockId=${encodeURIComponent(trade.stock_id)}`} className={buttonVariants({ variant: 'outline' })}>{t('ui.invest.trades.toDividend')}</Link> : undefined}
    >
      <dl className="grid gap-2">
        <PreviewLine label={t('ui.invest.list.date')}>{trade.date.replaceAll('-', '/')}</PreviewLine>
        {account && <PreviewLine label={t('ui.invest.form.account')}>{account}</PreviewLine>}
        {price > 0 && (
          <>
            <PreviewLine label={t('ui.invest.form.price')}><Money value={price} format="price" currency={currency} /></PreviewLine>
            <PreviewLine label={t('ui.invest.form.amount')}><Money value={amountOf(Number(trade.shares), price)} currency={currency} /></PreviewLine>
            <PreviewLine label={t('features.stocks.transactions.feeLabel')}><Money value={Number(trade.fee ?? 0)} currency={currency} /></PreviewLine>
            {sell && <PreviewLine label={t('features.stocks.transactions.taxLabel')}><Money value={Number(trade.tax ?? 0)} currency={currency} /></PreviewLine>}
            <PreviewLine strong label={t(sell ? 'ui.invest.trades.got' : 'ui.invest.trades.paid')}><Money value={tradeTotal(trade)} currency={currency} /></PreviewLine>
            {profit !== undefined && <PreviewLine label={t('ui.invest.realized')}><Gain value={profit} currency={currency} /></PreviewLine>}
          </>
        )}
        {Number(trade.day_trade) === 1 && <PreviewLine label={t('ui.invest.form.dayTrade')}>{t('ui.invest.trades.yes')}</PreviewLine>}
      </dl>
      {gift && <p className="type-body mt-4 rounded-control bg-surface2 px-4 py-3 text-text2 forced-colors:border">{t(canWrite ? 'ui.invest.trades.fromDividendHint' : 'ui.invest.trades.fromDividendInfo')}</p>}
      {trade.note && !gift && <p className="type-body mt-4 [overflow-wrap:anywhere] whitespace-pre-line text-text2">{trade.note}</p>}
    </Sheet>
  );
}
