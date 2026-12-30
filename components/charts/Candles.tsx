'use client';

import { useMemo } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { niceTicks, scale, textWidth } from '@/lib/chartScale';
import { ChartFrame, fitsLine, Readout, type ChartProps, type ReadoutItem, type TableData } from './ChartFrame';
import { axisLabels, formatValue, MASK } from './format';
import { useBox, useEntrance, useScrub } from './hooks';
import styles from './charts.module.css';

export interface Candle { date: string; open: number; high: number; low: number; close: number }
export interface CandleMark {
  /** 在第幾根。 */
  index: number;
  kind: 'buy' | 'sell';
  price: number;
  /** 上方數值與表格的說明，例如「買進 30 股，每股 1,085」。 */
  label: string;
}
export interface CandlesProps extends ChartProps {
  /** 圖的名稱，給報讀軟體。 */
  name: string;
  /** 由舊到新。 */
  candles: readonly Candle[];
  marks?: readonly CandleMark[];
  /** 橫軸的短字，例如「12/18」。 */
  labelOf: (date: string) => string;
}

/** 每一根至少這麼寬才看得出開盤和收盤。 */
const SLOT = 4;
const SHAPES = { buy: 'M0-7 7 6H-7Z', sell: 'M0 7-7-6H7Z' };

/** K 線：紅漲綠跌跟著設定走，漲是實心、跌是空心。放不下時只畫最近的，表格裡有全部。 */
export function Candles(props: CandlesProps) {
  const { name, candles, marks = [], labelOf, hidden = false, height } = props;
  const { t } = useT();
  const { ref, width, zoom } = useBox<HTMLDivElement>();
  const entering = useEntrance((props.state ?? 'ready') === 'ready' && width > 0);
  const tall = Math.round((height ?? (width && width < 480 ? 240 : 320)) + (zoom - 1) * 48);
  // 股價是公開的，不用遮；買賣是自己的，要遮。
  const mine = useMemo(() => (hidden ? [] : marks), [hidden, marks]);

  const plot = useMemo(() => {
    if (!width || !candles.length) return null;
    const font = 12 * zoom;
    const widest = Math.max(...candles.map((c) => textWidth(formatValue(c.high, 'price'), font)));
    const left = Math.ceil(widest) + 12, room = width - left;
    const skipped = Math.max(0, candles.length - Math.max(1, Math.floor(room / SLOT)));
    const shown = candles.slice(skipped), slot = Math.min(28, room / shown.length);
    const prices = [...shown.flatMap((c) => [c.low, c.high]), ...mine.filter((m) => m.index >= skipped).map((m) => m.price)];
    const low = Math.min(...prices), high = Math.max(...prices), pad = Math.max((high - low) * 0.06, high * 0.005);
    const nice = niceTicks(low, high, { count: 4 }), inner = nice.filter((v) => v >= low - pad && v <= high + pad), ticks = inner.length > 1 ? inner : nice;
    const bottom = tall - 24 * zoom, y = scale(Math.min(low - pad, ticks[0]), Math.max(high + pad, ticks[ticks.length - 1]), bottom, 10);
    const every = Math.max(1, Math.ceil((Math.max(...shown.map((c) => textWidth(labelOf(c.date), font))) + 14) / slot));
    return { left, slot, skipped, shown, ticks, names: axisLabels(ticks, 'price'), bottom, y, every, body: Math.max(1.5, Math.min(14, slot * 0.64)), x: (i: number) => left + (i + 0.5) * slot };
  }, [width, zoom, tall, candles, mine, labelOf]);

  const count = plot?.shown.length ?? 0, skipped = plot?.skipped ?? 0;
  const { active, handlers } = useScrub({ count, rest: Math.max(0, count - 1), locate: (px) => (plot ? Math.max(0, Math.min(count - 1, Math.floor((px - plot.left) / plot.slot))) : null) });
  const at = active ?? Math.max(0, count - 1), candle = plot?.shown[at];
  const price = (value: number) => formatValue(value, 'price');
  const parts = (c: Candle): ReadoutItem[] => [
    { label: t('features.stocks.portfolio.chartOpen'), value: price(c.open) }, { label: t('features.stocks.portfolio.chartHigh'), value: price(c.high) },
    { label: t('features.stocks.portfolio.chartLow'), value: price(c.low) }, { label: t('features.stocks.portfolio.chartClose'), value: price(c.close) },
  ];
  const notes = (i: number) => (hidden ? (marks.some((m) => m.index === i) ? MASK : '') : mine.filter((m) => m.index === i).map((m) => m.label).join('、'));
  const day = (date: string) => date.replaceAll('-', '/');
  const speak = (c: Candle, i: number) => [day(c.date), ...parts(c).map((p) => `${p.label} ${p.value}`), notes(i)].filter(Boolean).join('，');
  const wide = plot ? fitsLine(plot.shown.map(parts), width, zoom) : true;
  const table: TableData = {
    caption: name, head: [t('ui.chart.date'), ...parts(candles[0] ?? { date: '', open: 0, high: 0, low: 0, close: 0 }).map((p) => p.label!), t('ui.chart.note')],
    rows: candles.map((c, i) => ({ key: c.date, cells: [day(c.date), ...parts(c).map((p) => p.value), notes(i)] })).reverse(),
  };
  const highest = candles.reduce((most, c) => Math.max(most, c.high), 0), lowest = candles.reduce((least, c) => Math.min(least, c.low), Infinity);

  return (
    <div ref={ref} className={styles.root}>
      <ChartFrame
        {...props} count={candles.length} size={tall} table={table} note={skipped > 0 ? t('ui.invest.kline.recent', { count: count.toLocaleString('zh-TW') }) : undefined}
        readout={candle && <Readout title={day(candle.date)} items={wide ? parts(candle) : parts(candle).slice(-1)} note={notes(at + skipped)} tall />}
        legend={(
          <ul className={styles.legend} aria-hidden="true">
            <li><svg width="12" height="12" viewBox="0 0 12 12" fill="var(--text)"><path d="M6 1 11 11H1Z" /></svg>{t('features.stocks.portfolio.chartBuy')}</li>
            <li><svg width="12" height="12" viewBox="0 0 12 12" fill="var(--surface)" stroke="var(--text)"><path d="M6 11 1 1h10Z" /></svg>{t('features.stocks.portfolio.chartSell')}</li>
            <li><svg width="8" height="12" viewBox="0 0 8 12"><rect width="8" height="12" fill="var(--up)" /></svg>{t('features.stocks.portfolio.chartRising')}</li>
            <li><svg width="8" height="12" viewBox="0 0 8 12"><rect x=".75" y=".75" width="6.5" height="10.5" fill="none" stroke="var(--down)" strokeWidth="1.5" /></svg>{t('features.stocks.portfolio.chartFalling')}</li>
          </ul>
        )}
      >
        <div
          className={styles.plot} role="slider" tabIndex={0} style={{ height: tall }} aria-valuemin={1} aria-valuemax={count || 1} aria-valuenow={at + 1} aria-valuetext={candle ? speak(candle, at + skipped) : ''}
          aria-label={candles.length ? t('ui.invest.kline.summary', { name, from: day(candles[0].date), to: day(candles[candles.length - 1].date), high: price(highest), low: price(lowest) }) : name} {...handlers}
        >
          {plot && (
            <svg width={width} height={tall} aria-hidden="true" className={styles.svg}>
              {active !== null && <rect x={plot.x(at) - plot.slot / 2} y="0" width={plot.slot} height={plot.bottom} className={styles.column} />}
              {plot.ticks.map((tick, i) => (
                <g key={tick}>
                  <line x1={plot.left} x2={width} y1={plot.y(tick)} y2={plot.y(tick)} className={styles.grid} />
                  <text x={plot.left - 10} y={plot.y(tick)} dy=".35em" textAnchor="end">{plot.names[i]}</text>
                </g>
              ))}
              <g className={entering ? styles.reveal : undefined}>
                {plot.shown.map((c, i) => {
                  const up = c.close >= c.open, color = up ? 'var(--up)' : 'var(--down)', x = plot.x(i), top = plot.y(Math.max(c.open, c.close)), base = plot.y(Math.min(c.open, c.close));
                  return (
                    <g key={c.date} stroke={color} strokeWidth="1.25" fill={up ? color : 'var(--surface)'}>
                      <line x1={x} x2={x} y1={plot.y(c.high)} y2={plot.y(c.low)} />
                      <rect x={x - plot.body / 2} y={top} width={plot.body} height={Math.max(1.5, base - top)} />
                    </g>
                  );
                })}
              </g>
              {mine.filter((m) => m.index >= skipped).map((m, i) => (
                <path key={i} d={SHAPES[m.kind]} transform={`translate(${plot.x(m.index - skipped)} ${plot.y(m.price)})`} strokeWidth="1.5" fill={m.kind === 'buy' ? 'var(--text)' : 'var(--surface)'} stroke={m.kind === 'buy' ? 'var(--surface)' : 'var(--text)'} />
              ))}
              {plot.shown.map((c, i) => {
                if ((plot.shown.length - 1 - i) % plot.every !== 0) return null;
                const text = labelOf(c.date), half = textWidth(text, 12 * zoom) / 2;
                return <text key={c.date} x={Math.max(plot.left + half - 4, Math.min(plot.x(i), width - half))} y={plot.bottom + 14 * zoom} dy=".35em" textAnchor="middle">{text}</text>;
              })}
            </svg>
          )}
        </div>
      </ChartFrame>
    </div>
  );
}
