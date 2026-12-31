'use client';

import { useId, useMemo } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { dateTicks, daysBetween, linePath, lonely, niceTicks, placeLabels, runs, scale, textWidth, thin, type Gap, type Label, type Point } from '@/lib/chartScale';
import { ChartFrame, Readout, type ChartProps, type ReadoutItem, type TableData } from './ChartFrame';
import { axisLabels, formatValue, MASK, type ValueKind } from './format';
import { useBox, useEntrance, useScrub } from './hooks';
import styles from './charts.module.css';

export interface LineSeries {
  id: string;
  /** 圖例與報讀用的名稱。 */
  name: string;
  /** 和 dates 一樣長。沒有資料給 null，線會斷開，不會當成 0。 */
  values: readonly (number | null)[];
  /** 不給就依順序：主線深色實線，第二條灰色虛線，第三、四條用分類色。 */
  color?: string;
  dashed?: boolean;
}

export interface LineMark {
  /** YYYY-MM-DD，要在 dates 的範圍內。那天沒有開盤也可以，會放在實際的日期上。 */
  date: string;
  /** buy 是實心▲，sell 是空心▼，dividend 是◆。 */
  kind: 'buy' | 'sell' | 'dividend';
  /** 圖上的短字，例如「買 30」。擠不下會省略，仍會出現在上方數值與表格。 */
  label: string;
  /** 成交價。除息或不知道價格就不用給，標記會放在線上。 */
  value?: number;
}

export interface LineProps extends ChartProps {
  /** 由舊到新的日期，YYYY-MM-DD。間隔可以不一樣，會照實際天數排。 */
  dates: readonly string[];
  /** 1～4 條。 */
  series: readonly LineSeries[];
  /** 數字的寫法，預設金額。 */
  kind?: ValueKind;
  currency?: string;
  /** 水平參考線，例如「我的成本」。 */
  reference?: { value: number; name: string };
  /** 主線和參考線之間上色：上面淡紅、下面淡綠，跟著漲跌顏色設定走。 */
  shade?: boolean;
  /** 線下填色。只能單一序列，會強制從 0 開始。 */
  area?: boolean;
  marks?: readonly LineMark[];
}

const COLORS = ['var(--text)', 'var(--text3)', 'var(--cat2)', 'var(--cat4)'];
const SHAPES = { buy: 'M0-7.5 7.5 5.5h-15z', sell: 'M0 7.5-7.5-5.5h15z', dividend: 'M0-6.5 6.5 0 0 6.5-6.5 0z' };
const shortDate = (date: string) => `${Number(date.slice(5, 7))}/${Number(date.slice(8, 10))}`;

/** 折線圖：總資產、股價、績效。資產與股價不磨圓，兩點之間用直線。 */
export function Line(props: LineProps) {
  const { dates, series, kind = 'money', currency, reference, shade, area = false, marks = [], hidden = false, height } = props;
  const { t } = useT();
  const { ref, width, zoom } = useBox<HTMLDivElement>();
  const entering = useEntrance((props.state ?? 'ready') === 'ready' && width > 0);
  const id = useId();
  const tall = Math.round((height ?? (width && width < 480 ? 220 : 288)) + (zoom - 1) * 48);
  const secret = hidden && kind !== 'percent';
  const show = (value: number | null | undefined) => (value === null || value === undefined ? t('ui.chart.missing') : secret ? MASK : formatValue(value, kind, currency));
  const crossYear = dates.length > 1 && dates[0].slice(0, 4) !== dates[dates.length - 1].slice(0, 4);
  const fullDate = (date: string) => (crossYear ? `${date.slice(0, 4)}/${shortDate(date)}` : shortDate(date));

  const known = useMemo(() => dates.flatMap((_, i) => (series.some((s) => typeof s.values[i] === 'number') ? [i] : [])), [dates, series]);
  const last = known[known.length - 1] ?? 0;
  const single = known.length === 1;

  const plot = useMemo(() => {
    if (!width || !known.length) return null;
    const values = series.flatMap((s) => s.values.filter((v): v is number => typeof v === 'number'));
    if (reference) values.push(reference.value);
    for (const mark of marks) if (mark.value !== undefined) values.push(mark.value);
    const low = Math.min(...values), high = Math.max(...values);
    const nice = niceTicks(low, high, { zero: area, count: tall < 180 || low === high ? 2 : 4, integer: kind === 'money' && (!currency || currency === 'TWD') });
    // 不從 0 開始時，資料上下只留一點空間，刻度取落在裡面的。
    const pad = (high - low) * 0.06 || 1;
    const inner = nice.filter((v) => v >= low - pad && v <= high + pad);
    const loose = !area && inner.length >= 2;
    const ticks = loose ? inner : nice;
    const [from, to] = loose ? [low - pad, high + pad] : [nice[0], nice[nice.length - 1]];
    const names = secret ? [] : axisLabels(ticks, kind, currency);
    const font = 12 * zoom;
    const left = names.length ? Math.ceil(Math.max(...names.map((n) => textWidth(n, font)))) + 10 : 0;
    const tags = series.length > 1 && width >= 480 * zoom ? Math.ceil(Math.max(...series.map((s) => textWidth(s.name, font)))) + 14 : 0;
    const right = width - Math.max(8, tags), bottom = tall - 24 * zoom;
    const span = daysBetween(dates[0], dates[dates.length - 1]);
    const x = scale(0, span, left + 4, right), y = scale(from, to, bottom, 10);
    const xs = dates.map((date) => x(daysBetween(dates[0], date)));
    const lines = series.map((s) => dates.map((_, i): Gap => { const v = s.values[i]; return typeof v === 'number' ? [xs[i], y(v)] : null; }));
    return { ticks, names, left, right, bottom, x, y, xs, lines, span, tags, font };
  }, [width, zoom, tall, dates, series, reference, marks, area, kind, currency, secret, known.length]);

  const marked = useMemo(() => marks.flatMap((mark) => {
    if (!dates.length || mark.date < dates[0] || mark.date > dates[dates.length - 1]) return [];
    // 找最近的一筆資料，拖曳到那裡就會寫出這次買賣。
    const index = known.reduce((best, i) => (Math.abs(daysBetween(dates[i], mark.date)) < Math.abs(daysBetween(dates[best], mark.date)) ? i : best), known[0]);
    return [{ ...mark, index }];
  }), [marks, dates, known]);

  const { active, handlers } = useScrub({
    count: dates.length, rest: last,
    locate: (px) => (plot ? known.reduce((best, i) => (Math.abs(plot.xs[i] - px) < Math.abs(plot.xs[best] - px) ? i : best), known[0]) : null),
  });
  const index = active ?? last;
  const describe = (i: number) => {
    const extra = marked.filter((m) => m.index === i).map((m) => (secret ? m.label.replace(/\d.*/, MASK) : m.label) + (m.value !== undefined ? ` ${show(m.value)}` : ''));
    return { values: series.map((s) => ({ name: s.name, text: show(s.values[i]) })), extra };
  };
  const speak = (i: number) => {
    const { values, extra } = describe(i);
    return `${fullDate(dates[i])}，${values.map((v) => (series.length > 1 ? `${v.name} ${v.text}` : v.text)).concat(extra).join('，')}`;
  };

  const color = (i: number) => series[i].color ?? COLORS[i % COLORS.length];
  const dashed = (i: number) => series[i].dashed ?? (series[i].color === undefined && i === 1);

  // 標籤：參考線的名字最重要，再來是買賣點（新的優先）、日期。
  const labels = useMemo(() => {
    if (!plot) return null;
    const { x, y, left, right, bottom, font } = plot, line = 16 * zoom;
    type Data = { text: string; x: number; anchor: 'start' | 'middle' | 'end'; strong?: boolean };
    const spot = (text: string, anchor: Data['anchor'], ax: number, top: number, strong = false) => {
      const w = textWidth(text, strong ? font * 1.09 : font);
      return { x: anchor === 'end' ? ax - w : anchor === 'middle' ? ax - w / 2 : ax, y: top, w, h: line, data: { text, x: ax, anchor, strong } };
    };
    const list: Label<Data>[] = [];
    if (reference) {
      const text = `${reference.name} ${secret ? MASK : formatValue(reference.value, kind, currency)}`, ry = y(reference.value);
      list.push({ id: 'reference', spots: [spot(text, 'end', right, ry + 5, true), spot(text, 'end', right, ry - line - 5, true), spot(text, 'start', left + 4, ry + 5, true), spot(text, 'start', left + 4, ry - line - 5, true)] });
    }
    const spots = marked.map((mark) => {
      const at = plot.lines[0][mark.index];
      return { mark, cx: x(daysBetween(dates[0], mark.date)), cy: mark.value !== undefined ? y(mark.value) : at ? at[1] : bottom };
    });
    if (!secret) for (const [i, { mark, cx, cy }] of [...spots.entries()].reverse()) {
      const below = spot(mark.label, 'middle', cx, cy + 11, true), above = spot(mark.label, 'middle', cx, cy - 11 - line, true);
      list.push({ id: `mark${i}`, spots: [...(mark.kind === 'sell' ? [above, below] : [below, above]), spot(mark.label, 'start', cx + 12, cy - line / 2, true), spot(mark.label, 'end', cx - 12, cy - line / 2, true)] });
    }
    const placed = placeLabels(list, {
      bounds: { x: left, y: 0, w: right - left + 2, h: bottom }, gap: 4,
      lines: [...plot.lines.flatMap((l) => runs(thin(l, 400))), ...(reference ? [[[left, y(reference.value)], [right, y(reference.value)]] as Point[]] : [])],
      blocks: spots.map(({ cx, cy }) => ({ x: cx - 8, y: cy - 8, w: 16, h: 16 })),
    });
    // 線尾的名字：太近就往下推開。
    const ends = plot.tags ? plot.lines.map((l, i) => ({ i, y: [...l].reverse().find((p): p is Point => p !== null)?.[1] ?? 0 })).sort((a, b) => a.y - b.y) : [];
    for (let i = 1; i < ends.length; i += 1) ends[i].y = Math.max(ends[i].y, ends[i - 1].y + line);
    const spill = Math.max(0, (ends.at(-1)?.y ?? 0) - bottom);
    const most = Math.max(2, Math.min(6, Math.floor((right - left) / (64 * zoom))));
    const days = plot.span ? dateTicks(dates[0], dates[dates.length - 1], most) : [{ date: dates[0], unit: 'day' as const }];
    const when = placeLabels(days.map(({ date, unit }) => {
      const text = unit === 'day' ? shortDate(date) : unit === 'year' || (date.slice(5, 7) === '01' && crossYear) ? t('ui.chart.year', { year: date.slice(0, 4) }) : t('ui.chart.month', { month: Number(date.slice(5, 7)) });
      const cx = x(daysBetween(dates[0], date)), top = bottom + 6 * zoom;
      return { id: date, spots: [spot(text, 'middle', cx, top), spot(text, 'end', width, top), spot(text, 'start', left, top)].filter((b, i) => i === 0 || Math.abs(b.x + b.w / 2 - cx) < b.w) };
    }).reverse(), { bounds: { x: 0, y: bottom, w: width, h: tall - bottom + 4 }, gap: 10 });
    return { placed: [...placed.values(), ...when.values()], spots, ends: ends.map((e) => ({ ...e, y: e.y - spill })) };
  }, [plot, marked, reference, secret, kind, currency, zoom, dates, tall, width, crossYear, t]);

  const now = describe(index);
  const items: ReadoutItem[] = now.values.map((v, i) => ({ label: series.length > 1 ? v.name : undefined, value: v.text, color: series.length > 1 ? color(i) : undefined }));
  const table: TableData = useMemo(() => ({
    caption: series.map((s) => s.name).join('、'),
    head: [t('ui.chart.date'), ...series.map((s) => s.name), ...(marks.length ? [t('ui.chart.note')] : [])],
    // 最新的在最上面。
    rows: [...dates.keys()].reverse().map((i) => {
      const { values, extra } = describe(i);
      return { key: dates[i], cells: [dates[i].replaceAll('-', '/'), ...values.map((v) => v.text), ...(marks.length ? [extra.join('、')] : [])] };
    }),
  }), [dates, series, marks, marked, secret, kind, currency, t]);

  const main = known.map((i) => series[0]?.values[i]).filter((v): v is number => typeof v === 'number');
  const summary = main.length ? t('ui.chart.lineSummary', {
    name: series.map((s) => s.name).join('、'), from: fullDate(dates[known[0]]), to: fullDate(dates[last]), last: show(series[0].values[last]), high: show(Math.max(...main)), low: show(Math.min(...main)),
  }) : '';
  const zero = plot && plot.ticks.includes(0) && !area ? plot.y(0) : null;

  return (
    <div ref={ref} className={styles.root}>
      <ChartFrame
        {...props} count={known.length} size={tall} table={table}
        readout={known.length ? <Readout title={fullDate(dates[index])} items={items} note={now.extra.join('、')} tall={series.length > 1} /> : null}
        note={single ? t('ui.chart.single') : undefined}
        legend={series.length > 1 && plot && !plot.tags && <Legend items={series.map((s, i) => ({ name: s.name, color: color(i), dashed: dashed(i) }))} />}
      >
        <div
          className={styles.plot} role="slider" tabIndex={0} style={{ height: tall }}
          aria-label={summary} aria-valuemin={1} aria-valuemax={dates.length} aria-valuenow={index + 1} aria-valuetext={known.length ? speak(index) : ''} {...handlers}
        >
          {plot && labels && (
            <svg width={width} height={tall} aria-hidden="true" className={styles.svg}>
              <defs>
                {area && <linearGradient id={`${id}area`} x1="0" x2="0" y1="0" y2="1"><stop offset="0" stopColor={color(0)} className={styles.areaTop} /><stop offset="1" stopColor={color(0)} stopOpacity="0" /></linearGradient>}
                {reference && <><clipPath id={`${id}up`}><rect x="0" y="0" width={width} height={Math.max(0, plot.y(reference.value))} /></clipPath><clipPath id={`${id}down`}><rect x="0" y={plot.y(reference.value)} width={width} height={tall} /></clipPath></>}
              </defs>
              {plot.ticks.map((tick, i) => (
                <g key={tick}>
                  <line x1={plot.left} x2={plot.right} y1={plot.y(tick)} y2={plot.y(tick)} className={tick === 0 ? styles.zero : styles.grid} />
                  {plot.names[i] && <text x={plot.left - 10} y={plot.y(tick)} dy=".35em" textAnchor="end">{plot.names[i]}</text>}
                </g>
              ))}
              {zero === null ? null : <line x1={plot.left} x2={plot.right} y1={zero} y2={zero} className={styles.zero} />}
              <g className={entering ? styles.reveal : undefined}>
                {area && runs(thin(plot.lines[0])).filter((r) => r.length > 1).map((run, i) => (
                  <path key={i} d={`${linePath(run)}L${run[run.length - 1][0]} ${plot.bottom}L${run[0][0]} ${plot.bottom}Z`} fill={`url(#${id}area)`} />
                ))}
                {shade && reference && (['up', 'down'] as const).map((side) => runs(plot.lines[0]).filter((r) => r.length > 1).map((run, i) => (
                  <path key={side + i} d={`${linePath(run)}L${run[run.length - 1][0]} ${plot.y(reference.value)}L${run[0][0]} ${plot.y(reference.value)}Z`} fill={`var(--${side}-soft)`} clipPath={`url(#${id}${side})`} />
                )))}
                {reference && <line x1={plot.left} x2={plot.right} y1={plot.y(reference.value)} y2={plot.y(reference.value)} className={styles.reference} />}
                {[...plot.lines.entries()].reverse().map(([i, points]) => (
                  <g key={series[i].id}>
                    <path d={linePath(thin(points))} className={i === 0 ? styles.mainLine : styles.otherLine} stroke={color(i)} strokeDasharray={dashed(i) ? '5 4' : undefined} />
                    {lonely(points).map(([cx, cy]) => <circle key={cx} cx={cx} cy={cy} r="3" fill={color(i)} />)}
                  </g>
                ))}
              </g>
              {labels.spots.map(({ mark, cx, cy }, i) => <path key={i} d={SHAPES[mark.kind]} transform={`translate(${cx} ${cy})`} className={styles.mark} data-kind={mark.kind} />)}
              {plot.lines.map((points, i) => {
                const end = points[last];
                return end && active === null ? <circle key={i} cx={end[0]} cy={end[1]} r={i ? 3.5 : 5} fill={color(i)} className={styles.dot} /> : null;
              })}
              {labels.placed.map((b) => b.data && <text key={`${b.data.text}${b.x}`} x={b.data.x} y={b.y + b.h / 2} dy=".35em" textAnchor={b.data.anchor} className={b.data.strong ? styles.strong : undefined}>{b.data.text}</text>)}
              {labels.ends.map(({ i, y }) => <text key={series[i].id} x={plot.right + 10} y={y} dy=".35em" className={i ? undefined : styles.strong}>{series[i].name}</text>)}
              {active !== null && (
                <g>
                  <line x1={plot.xs[index]} x2={plot.xs[index]} y1={4} y2={plot.bottom} className={styles.cursor} />
                  {plot.lines.map((points, i) => { const p = points[index]; return p && <circle key={i} cx={p[0]} cy={p[1]} r="6" fill={color(i)} className={styles.dot} />; })}
                </g>
              )}
            </svg>
          )}
        </div>
      </ChartFrame>
    </div>
  );
}

export function Legend({ items }: { items: { name: string; color: string; dashed?: boolean; hatched?: boolean; block?: boolean }[] }) {
  return (
    <ul className={styles.legend}>
      {items.map((item) => (
        <li key={item.name}>
          <i data-dashed={item.dashed || undefined} data-hatched={item.hatched || undefined} data-block={item.block || item.hatched || undefined} style={{ color: item.color }} />{item.name}
        </li>
      ))}
    </ul>
  );
}
