'use client';

import { useId, useMemo, useRef } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { niceTicks, scale, textWidth } from '@/lib/chartScale';
import { ChartFrame, fitsLine, Readout, type ChartProps, type ReadoutItem, type TableData } from './ChartFrame';
import { axisLabels, formatShort, formatValue, MASK } from './format';
import { useBarMotion, useBox, useScrub } from './hooks';
import { Legend } from './Line';
import styles from './charts.module.css';

export interface BarSeries {
  id: string;
  name: string;
  color: string;
  /** 斜線：還沒發生、只是預估的。 */
  hatched?: boolean;
}

export interface BarGroup {
  /** 不重複的鍵，例如 2026-12。 */
  id: string;
  /** 橫軸的短字，例如「12月」。 */
  label: string;
  /** 上方數值與報讀用的完整名稱，例如「2026 年 12 月」。不給就用 label。 */
  title?: string;
  /** 和 series 同順序。null 是沒有資料，0 是真的 0；兩種都不畫，但文字會分開寫。 */
  values: readonly (number | null)[];
}

export interface BarsProps extends ChartProps {
  series: readonly BarSeries[];
  groups: readonly BarGroup[];
  /** side：並排（收入、支出）。stack：疊起來（已領、預估）。預設 side。 */
  mode?: 'side' | 'stack';
  currency?: string;
  /** 每一組另外算一個數字寫在上方，例如結餘。null 就不寫。 */
  extra?: { name: string; of: (values: readonly (number | null)[]) => number | null };
  /** 一開始停在哪一組，預設最後一組有資料的。 */
  rest?: number;
  /** 點一下或按 Enter 時呼叫，用來在下方列出明細。 */
  onPick?: (index: number) => void;
}

/** 外側兩個角是圓的長條，靠近 0 線的一端是直角。 */
function bar(x: number, w: number, from: number, to: number, round = true): string {
  const up = to < from, h = Math.abs(to - from), r = round ? Math.min(4, w / 2, h) : 0, s = up ? 1 : -1;
  return `M${x} ${from}V${to + r * s}Q${x} ${to} ${x + r} ${to}H${x + w - r}Q${x + w} ${to} ${x + w} ${to + r * s}V${from}Z`;
}

/** 長條圖：月收支並排、股利 12 個月。一定從 0 開始。 */
export function Bars(props: BarsProps) {
  const { series, groups, mode = 'side', currency, extra, hidden = false, height, onPick } = props;
  const { t } = useT();
  const { ref, width, zoom } = useBox<HTMLDivElement>();
  const bars = useRef<SVGGElement>(null);
  const id = useId();
  const tall = Math.round((height ?? (width && width < 480 ? 220 : 280)) + (zoom - 1) * 48);
  const show = (value: number | null | undefined) => (typeof value !== 'number' ? t('ui.chart.missing') : hidden ? MASK : formatValue(value, 'money', currency));
  const known = groups.flatMap((g, i) => (g.values.some((v) => typeof v === 'number') ? [i] : []));
  const filled = groups.flatMap((g, i) => (g.values.some((v) => v) ? [i] : []));
  const rest = props.rest ?? known[known.length - 1] ?? 0;

  const plot = useMemo(() => {
    if (!width || !groups.length) return null;
    const sums = groups.map((g) => {
      const list = g.values.map((v) => v ?? 0);
      return mode === 'stack' ? [list.reduce((a, b) => a + Math.max(0, b), 0), list.reduce((a, b) => a + Math.min(0, b), 0)] : [Math.max(0, ...list), Math.min(0, ...list)];
    });
    const ticks = niceTicks(Math.min(...sums.map((s) => s[1])), Math.max(...sums.map((s) => s[0])), { zero: true, count: tall < 180 ? 2 : 4, integer: !currency || currency === 'TWD' });
    const names = hidden ? [] : axisLabels(ticks, 'money', currency);
    const font = 12 * zoom, left = names.length ? Math.ceil(Math.max(...names.map((n) => textWidth(n, font)))) + 10 : 0;
    const bottom = tall - 24 * zoom, y = scale(ticks[0], ticks[ticks.length - 1], bottom, 8);
    const band = (width - left) / groups.length;
    const each = mode === 'side' ? series.length : 1, gap = band > 40 ? 4 : 2;
    const thick = Math.min(28, Math.max(2, (band * 0.66 - gap * (each - 1)) / each));
    // 橫軸的字放不下就隔幾個寫一個，最後一個一定寫。
    const need = Math.max(...groups.map((g) => textWidth(g.label, font))) + 8;
    const skip = Math.max(1, Math.ceil(need / band));
    const middle = (i: number) => Math.min(left + (i + 0.5) * band, width - textWidth(groups[i].label, font) / 2);
    // 最後一個靠右對齊時會往左擠，壓到前一個就不寫前一個。
    const end = middle(groups.length - 1) - textWidth(groups[groups.length - 1].label, font) / 2 - 4;
    const labelled = groups.flatMap((g, i) => (i === groups.length - 1 || ((groups.length - 1 - i) % skip === 0 && middle(i) + textWidth(g.label, font) / 2 <= end) ? [i] : []));
    return { ticks, names, left, bottom, y, band, gap, thick, each, middle, labelled };
  }, [width, zoom, tall, groups, series.length, mode, currency, hidden]);

  useBarMotion(bars, plot?.y(0) ?? 0, plot);

  const { active, handlers } = useScrub({ count: groups.length, rest, onPick, locate: (px) => (plot ? Math.max(0, Math.min(groups.length - 1, Math.floor((px - plot.left) / plot.band))) : null) });
  const index = Math.min(active ?? rest, Math.max(0, groups.length - 1)), group = groups[index];
  const parts = (g: BarGroup) => [
    ...series.map((s, i) => ({ name: s.name, value: show(g.values[i]), color: s.color })),
    ...(extra ? [{ name: extra.name, value: show(extra.of(g.values)), color: undefined }] : []),
  ];
  const speak = (g: BarGroup) => `${g.title ?? g.label}，${parts(g).map((p) => `${p.name} ${p.value}`).join('，')}`;
  const cells = groups.map((g) => parts(g).map((p) => ({ label: p.name, value: p.value })));
  const brief = !hidden && !fitsLine(cells, width, zoom);
  const items: ReadoutItem[] = !group ? [] : brief ? [...group.values, ...(extra ? [extra.of(group.values)] : [])].map((v, i) => ({ label: cells[index][i].label, value: typeof v === 'number' ? formatShort(v) : t('ui.chart.missing') })) : cells[index];
  const table: TableData = {
    caption: series.map((s) => s.name).join('、'),
    head: [t('ui.chart.period'), ...series.map((s) => s.name), ...(extra ? [extra.name] : [])],
    rows: groups.map((g) => ({ key: g.id, cells: [g.title ?? g.label, ...parts(g).map((p) => p.value)] })),
  };
  const summary = t('ui.chart.barsSummary', {
    name: series.map((s) => s.name).join('、'), from: groups[0]?.title ?? groups[0]?.label ?? '', to: groups.at(-1)?.title ?? groups.at(-1)?.label ?? '',
    totals: series.map((s, i) => `${s.name} ${show(groups.reduce((sum, g) => sum + (g.values[i] ?? 0), 0))}`).join('，'),
  });

  return (
    <div ref={ref} className={styles.root}>
      <ChartFrame
        {...props} count={filled.length} size={tall} table={table}
        readout={group && <Readout title={group.title ?? group.label} items={items} tall={items.length > 1} />}
        legend={series.length > 1 && <Legend items={series.map((s) => ({ name: s.name, color: s.color, hatched: s.hatched, block: true }))} />}
      >
        <div
          className={styles.plot} role="slider" tabIndex={0} style={{ height: tall }} data-pick={onPick ? '' : undefined}
          aria-label={summary} aria-valuemin={1} aria-valuemax={groups.length} aria-valuenow={index + 1} aria-valuetext={group ? speak(group) : ''} {...handlers}
        >
          {plot && (
            <svg width={width} height={tall} aria-hidden="true" className={styles.svg}>
              <defs>
                {series.map((s, i) => s.hatched && (
                  <pattern key={s.id} id={`${id}h${i}`} width="6" height="6" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><rect width="6" height="6" fill={s.color} opacity=".14" /><rect width="2.2" height="6" fill={s.color} /></pattern>
                ))}
              </defs>
              {active !== null && <rect x={plot.left + index * plot.band + 1} y="0" width={plot.band - 2} height={plot.bottom} rx="8" className={styles.column} />}
              {plot.ticks.map((tick, i) => (
                <g key={tick}>
                  <line x1={plot.left} x2={width} y1={plot.y(tick)} y2={plot.y(tick)} className={tick === 0 ? styles.zero : styles.grid} />
                  {plot.names[i] && <text x={plot.left - 10} y={plot.y(tick)} dy=".35em" textAnchor="end">{plot.names[i]}</text>}
                </g>
              ))}
              <g ref={bars}>
                {groups.map((g, at) => {
                  const middle = plot.left + (at + 0.5) * plot.band, all = plot.each * plot.thick + (plot.each - 1) * plot.gap;
                  let up = 0, down = 0;
                  const lastUp = g.values.reduce<number>((l, v, i) => ((v ?? 0) > 0 ? i : l), -1);
                  const pile = mode === 'stack' && { 'data-bar': g.id, 'data-size': plot.y(0) - plot.y(g.values.reduce<number>((sum, v) => sum + (v ?? 0), 0)) };
                  return (
                    <g key={g.id} {...pile}>
                      {g.values.map((v, i) => {
                        if (!v) return null;
                        const x = mode === 'side' ? middle - all / 2 + i * (plot.thick + plot.gap) : middle - plot.thick / 2;
                        let base = 0;
                        if (mode === 'stack') { if (v > 0) { base = up; up += v; } else { base = down; down += v; } }
                        const from = plot.y(base) - (mode === 'stack' && base > 0 ? 2 : 0), to = plot.y(base + v);
                        if (Math.abs(from - to) < 0.2) return null;
                        const fill = series[i].hatched ? `url(#${id}h${i})` : series[i].color;
                        return <path key={series[i].id} data-bar={mode === 'side' ? `${g.id}:${series[i].id}` : undefined} data-size={from - to} d={bar(x, plot.thick, from, v > 0 ? Math.min(to, from) : to, mode === 'side' || i === lastUp || v < 0)} fill={fill} stroke={series[i].hatched ? series[i].color : undefined} strokeWidth={series[i].hatched ? 1 : undefined} />;
                      })}
                    </g>
                  );
                })}
              </g>
              {plot.labelled.map((i) => (
                <text key={groups[i].id} x={plot.middle(i)} y={plot.bottom + 14 * zoom} dy=".35em" textAnchor="middle" className={active === i ? styles.strong : undefined}>{groups[i].label}</text>
              ))}
            </svg>
          )}
        </div>
      </ChartFrame>
    </div>
  );
}
