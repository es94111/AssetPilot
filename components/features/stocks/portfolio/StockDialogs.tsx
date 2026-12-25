'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { Money } from '@/components/ui/Money';
import StockHistoryDialog from '../StockHistoryDialog';
import { DeleteDialog } from '../shared/DeleteDialog';
import { DividendForm } from '../shared/DividendForm';
import { formatShares } from '../shared/Figures';
import type { LedgerApi } from '../shared/ledgerApi';
import { realizedOf, type Holding } from '../shared/model';
import { AddStockForm, EditStockForm } from '../shared/StockForm';
import { RecordDialogs } from '../shared/RecordDialogs';
import { TradeForm } from '../shared/TradeForm';
import type { RecordItem } from './RecordList';
import type { Records } from './useRecords';

/** 正在做什麼。stock 是哪一檔，記買進時可以沒有（讓使用者選）。 */
export type Doing =
  | { kind: 'buy'; stock?: Holding }
  | { kind: 'sell'; stock?: Holding }
  | { kind: 'add' }
  | { kind: 'dividend'; stock: Holding }
  | { kind: 'rename'; stock: Holding }
  | { kind: 'candles'; stock: Holding }
  | { kind: 'delete'; stock: Holding }
  | { kind: 'edit'; stock: Holding; item: RecordItem }
  | { kind: 'remove'; stock: Holding; item: RecordItem };

export function StockDialogs({ doing, stocks, source, api, onChange, onOpen, onStockDeleted }: {
  doing: Doing | null; stocks: readonly Holding[]; source: Records; api: LedgerApi;
  onChange: (doing: Doing | null) => void;
  /** 記好之後切到那一檔。 */
  onOpen: (id: string) => void; onStockDeleted: () => void;
}) {
  const { t } = useT();
  if (!doing) return null;
  const close = () => onChange(null);
  if (doing.kind === 'add') return <AddStockForm onClose={close} onSaved={onOpen} />;
  if (doing.kind === 'buy' || doing.kind === 'sell') return <TradeForm stocks={stocks} stockId={doing.stock?.id} type={doing.kind} onClose={close} onSaved={doing.stock ? undefined : onOpen} />;

  const { stock } = doing, name = stock.name || stock.symbol;
  const currency = stock.currency === 'TWD' ? undefined : stock.currency;
  if (doing.kind === 'dividend') return <DividendForm stock={stock} onClose={close} />;
  if (doing.kind === 'rename') return <EditStockForm stock={stock} onClose={close} />;
  if (doing.kind === 'candles') return <StockHistoryDialog stock={stock} open onOpenChange={(open) => { if (!open) close(); }} />;

  if (doing.kind === 'delete') {
    const { records } = source;
    const effects = [
      records ? (records.trades.length + records.dividends.length > 0 && t('ui.invest.del.records', { trades: records.trades.length, dividends: records.dividends.length })) : t('ui.invest.del.recordsUnknown'),
      (stock.totalShares > 0 || realizedOf(stock) !== 0 || stock.totalDividend > 0) && t('ui.invest.del.totals'),
    ].filter((effect): effect is string => Boolean(effect));
    return (
      <DeleteDialog
        title={t('ui.invest.del.stock')} name={name} detail={[stock.symbol, stock.totalShares > 0 && t('features.stocks.portfolio.shareUnit', { count: formatShares(stock.totalShares) })].filter(Boolean).join(' · ')}
        amount={stock.totalShares > 0 && stock.currentPrice > 0 ? <Money value={stock.marketValue} currency={currency} /> : undefined}
        effects={effects} done={t('ui.tx.del.done', { name })} run={() => api.remove(`/api/stocks/${stock.id}`)} onClose={close} onDeleted={() => { close(); onStockDeleted(); }}
      />
    );
  }

  return <RecordDialogs doing={doing} stocks={stocks} onChange={onChange} />;
}
