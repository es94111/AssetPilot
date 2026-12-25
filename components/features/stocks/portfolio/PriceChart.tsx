'use client';

import { useId, useMemo, useState } from 'react';
import { Line, type LineMark } from '@/components/charts';
import { useHomeData } from '@/components/features/home/useHomeData';
import { useT } from '@/components/i18n/I18nProvider';
import { useHideAmounts } from '@/lib/displayPreferences';
import type { StockHistoryCandle } from '@/lib/stockHistory';
import { formatShares } from '../shared/Figures';
import { isDate, isHeld, isPriced, type Holding, type Trade } from '../shared/model';
import { chartPoints, periodStart, PERIODS, type Period } from './chart';
import styles from './invest.module.css';

/** 走勢圖：收盤價、我的成本、買賣點。一年以內只讀一次，切換期間不用再等。 */
export function PriceChart({ stock, trades, today }: { stock: Holding; trades: readonly Trade[] | null; today: string }) {
  const { t } = useT();
  const [hidden] = useHideAmounts();
  const name = useId();
  const [period, setPeriod] = useState<Period>('year');
  const taiwan = stock.market !== 'US';
  const first = useMemo(() => (trades ?? []).reduce((least, trade) => (trade.date < least ? trade.date : least), today), [trades, today]);
  const year = periodStart('year', today, first), from = periodStart(period, today, first);
  const url = taiwan ? `/api/stocks/${encodeURIComponent(stock.id)}/history?from=${from < year ? from : year}&to=${today}` : null;
  const history = useHomeData<{ candles?: StockHistoryCandle[] }>(url);
  const candles = Array.isArray(history.data?.candles) ? history.data.candles : null;

  const { dates, values } = useMemo(
    () => chartPoints(candles ?? [], from, isPriced(stock) && isDate(stock.quoteDate) ? { date: stock.quoteDate, close: stock.currentPrice } : null),
    [candles, from, stock],
  );
  const series = useMemo(() => [{ id: 'close', name: t('ui.invest.chart.close'), values }], [values, t]);
  const marks = useMemo((): LineMark[] => (trades ?? []).filter((trade) => Number(trade.price) > 0).map((trade) => ({
    date: trade.date, kind: trade.type, value: Number(trade.price),
    label: t(trade.type === 'buy' ? 'ui.invest.chart.buy' : 'ui.invest.chart.sell', { count: formatShares(Number(trade.shares)) }),
  })), [trades, t]);
  const reference = useMemo(() => (isHeld(stock) && stock.avgCost > 0 ? { value: stock.avgCost, name: t('ui.invest.chart.cost') } : undefined), [stock, t]);

  if (!taiwan) return <p className="type-body rounded-control bg-surface2 px-4 py-3 text-text2 forced-colors:border">{t('ui.invest.chart.taiwanOnly')}</p>;
  const failed = !candles && (history.error || (history.data && !history.loading));
  return (
    <div data-testid="price-chart">
      <Line
        dates={dates} series={series} kind="price" marks={marks} reference={reference} shade hidden={hidden}
        state={candles ? 'ready' : failed ? 'error' : 'loading'} updating={Boolean(candles) && history.loading} onRetry={history.reload} emptyText={t('ui.invest.chart.empty')}
      />
      <div role="radiogroup" aria-label={t('ui.invest.chart.period')} className={`mt-2 ${styles.periods}`}>
        {PERIODS.map((key) => (
          <label key={key} className={styles.period}>
            <input type="radio" name={name} value={key} checked={key === period} onChange={() => setPeriod(key)} />{t(`ui.invest.chart.${key}`)}
          </label>
        ))}
      </div>
    </div>
  );
}
