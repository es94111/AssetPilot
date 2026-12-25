'use client';

import { useCallback, useMemo, useState } from 'react';
import { Candles, type CandleMark } from '@/components/charts';
import { useHomeData } from '@/components/features/home/useHomeData';
import { useT } from '@/components/i18n/I18nProvider';
import { ErrorState } from '@/components/ui/AsyncState';
import { Dialog, DialogContent, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Segmented } from '@/components/ui/Segmented';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useHideAmounts } from '@/lib/displayPreferences';
import { formatPrice } from '@/lib/money';
import { aggregateStockHistory, getStockHistoryBucketKey, type StockHistoryCandle, type StockHistoryInterval, type StockHistoryTrade } from '@/lib/stockHistory';
import { formatShares } from './shared/Figures';

const text = 'features.stocks.portfolio';

/** 台股的日、週、月 K 線，標出買賣點。平常看的走勢圖在個股頁。 */
export default function StockHistoryDialog({ stock, open, onOpenChange }: { stock: { id: string; symbol: string; name: string } | null; open: boolean; onOpenChange: (open: boolean) => void }) {
  const { t } = useT();
  const [hidden] = useHideAmounts();
  const [interval, setInterval] = useState<StockHistoryInterval>('day');
  const history = useHomeData<{ candles?: StockHistoryCandle[]; transactions?: StockHistoryTrade[] }>(open && stock ? `/api/stocks/${encodeURIComponent(stock.id)}/history` : null);
  const candles = Array.isArray(history.data?.candles) ? history.data.candles : null, trades = history.data?.transactions;
  const failed = !candles && !history.loading;
  const title = `${stock ? `${stock.name || stock.symbol} ${stock.symbol} · ` : ''}${t(`${text}.historyChart`)}`;

  const bars = useMemo(() => aggregateStockHistory(candles ?? [], interval), [candles, interval]);
  const marks = useMemo(() => {
    const index = new Map(bars.map((bar, i) => [getStockHistoryBucketKey(bar.date, interval), i]));
    return (trades ?? []).flatMap((trade): CandleMark[] => {
      const at = index.get(getStockHistoryBucketKey(trade.date, interval));
      return at === undefined || !(trade.price > 0) ? [] : [{ index: at, kind: trade.type, price: trade.price, label: `${t(trade.type === 'buy' ? 'ui.invest.record.buy' : 'ui.invest.record.sell', { count: formatShares(trade.shares) })} × ${formatPrice(trade.price)}` }];
    });
  }, [bars, trades, interval, t]);
  const labelOf = useCallback((date: string) => (interval === 'month' ? date.slice(2, 7).replace('-', '/') : `${Number(date.slice(5, 7))}/${Number(date.slice(8, 10))}`), [interval]);

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-5xl">
        <DialogHeader><DialogTitle className="pe-10">{title}</DialogTitle></DialogHeader>
        <Segmented<StockHistoryInterval>
          label={t(`${text}.chartInterval`)} value={interval} onChange={setInterval} className="justify-self-start"
          options={[{ value: 'day', label: t(`${text}.intervalDay`) }, { value: 'week', label: t(`${text}.intervalWeek`) }, { value: 'month', label: t(`${text}.intervalMonth`) }]}
        />
        {candles ? <Candles key={interval} name={title} candles={bars} marks={marks} labelOf={labelOf} hidden={hidden} updating={history.loading} emptyText={t(`${text}.chartNoData`)} />
          : failed ? <ErrorState error={history.error} title={t(`${text}.chartUnavailable`)} onRetry={history.reload} />
            : <Loading><Skeleton className="h-64 w-full rounded-card" /></Loading>}
      </DialogContent>
    </Dialog>
  );
}
