'use client';

import { useMemo } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { HEAT_LEVELS, monthCells, rankLevels, weekColumns, type WeekStart } from '@/lib/chartScale';
import { ChartFrame, Readout, type ChartProps, type TableData } from './ChartFrame';
import { formatTiny, MASK } from './format';
import { useBox, useScrub } from './hooks';
import styles from './charts.module.css';

interface HeatmapBase extends Omit<ChartProps, 'height'> {
  /** 日期 YYYY-MM-DD 對應當天的金額。沒有的日期就是沒有花錢。 */
  amounts: Readonly<Record<string, number>>;
  /** 帳本時區的今天。今天有外框，之後的日子是淡的。 */
  today: string;
  /** 一週從星期幾開始，0 是週日、1 是週一。預設 1。 */
  weekStart?: WeekStart;
  /** 選好的那一天，會一直有外框。 */
  selected?: string;
  /** 點一天或按 Enter 時呼叫，用來選那一天或打開明細。 */
  onPick?: (date: string, by: 'key' | 'pointer') => void;
  /** amounts 裡的 0 代表有紀錄、金額剛好是 0：用最淺的顏色，也算一天。預設 0 等於沒有紀錄。 */
  countZero?: boolean;
  /** 收入用藍色，文字也改成「沒有收入」。預設支出。 */
  tone?: 'expense' | 'income';
  /** 金額的幣別，預設台幣。 */
  currency?: string;
  /** 合計。每天的金額捨入過時，用伺服器算好的才會和其他地方相同。 */
  total?: number;
}
export type HeatmapProps = HeatmapBase & (
  | { /** 單月月曆，YYYY-MM。 */ month: string; from?: undefined; to?: undefined }
  | { month?: undefined; /** 整年週格的第一天。 */ from: string; /** 最後一天。 */ to: string }
);

const WEEK = ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat'] as const;

/** 每日消費（或收入）。深淺依「有花錢那幾天」的排名分五級，付房租那天不會讓其他天都變白。 */
export function Heatmap(props: HeatmapProps) {
  const { amounts, today, weekStart = 1, hidden = false, selected, onPick, month, tone: kind = 'expense', currency, countZero = false } = props;
  const { t } = useT();
  const { ref, width, zoom } = useBox<HTMLDivElement>();
  const from = month ? `${month}-01` : props.from!;
  const to = month ? `${month}-${String(new Date(Date.UTC(Number(month.slice(0, 4)), Number(month.slice(5, 7)), 0)).getUTCDate()).padStart(2, '0')}` : props.to!;
  const week = WEEK.map((_, i) => t(`ui.chart.week.${WEEK[(i + weekStart) % 7]}`));

  const has = (date: string) => amounts[date] > 0 || (countZero && amounts[date] === 0);
  const { days, level } = useMemo(() => {
    const columns = weekColumns(from, to, weekStart), list = columns.flat().filter((d): d is string => d !== null);
    const ranks = rankLevels(list.map((d) => amounts[d]));
    return { days: list, level: new Map(list.map((d, i) => [d, ranks[i] || (countZero && amounts[d] === 0 ? 1 : 0)])) };
  }, [amounts, from, to, weekStart, countZero]);
  const spent = days.filter(has), total = props.total ?? days.reduce((sum, d) => sum + (amounts[d] ?? 0), 0);
  const show = (value: number) => (hidden ? MASK : formatTiny(value, currency));
  const income = kind === 'income';

  // ── 版面 ──
  const monthly = month !== undefined;
  const cells = useMemo(() => (monthly ? monthCells(month, weekStart) : []), [monthly, month, weekStart]);
  const gap = monthly ? 4 : 3, cellHeight = Math.round(monthly ? 36 + (zoom - 1) * 14 : 0);
  const columns = useMemo(() => (monthly ? [] : weekColumns(from, to, weekStart)), [monthly, from, to, weekStart]);
  const gutter = Math.round(22 * zoom), head = Math.round(20 * zoom);
  // 整年放不下時切成兩段或更多段，不縮到看不清楚，也不用左右捲。
  const blocks = monthly || !width ? 1 : Math.max(1, Math.ceil((columns.length * 13) / Math.max(1, width - gutter)));
  const perBlock = Math.ceil(columns.length / blocks);
  // 格子最大 18；寬螢幕放大到一整年剛好排滿（最多 54 週），期間短的時候也不會更大。
  const biggest = Math.max(18, (width - gutter + gap) / 54 - gap);
  const size = monthly ? 0 : Math.min(biggest, Math.max(4, (width - gutter + gap) / perBlock - gap)), step = size + gap;
  const blockHeight = head + 7 * step + 8;
  const place = (at: number) => ({ x: gutter + (at % perBlock) * step, y: Math.floor(at / perBlock) * blockHeight + head });

  const lead = cells.findIndex((d) => d !== null);
  const locate = (px: number, py: number) => {
    let date: string | null | undefined;
    if (monthly) {
      const column = Math.floor(px / ((width + gap) / 7)), row = Math.floor(py / (cellHeight + gap));
      date = cells[row * 7 + column];
    } else {
      const block = Math.floor(py / blockHeight), column = Math.floor((px - gutter) / step), row = Math.floor((py - block * blockHeight - head) / step);
      date = column < 0 || column >= perBlock || row < 0 || row > 6 ? null : columns[block * perBlock + column]?.[row];
    }
    return date ? days.indexOf(date) : null;
  };
  const rest = Math.max(0, days.includes(today) ? days.indexOf(today) : days.length - 1);
  // 月曆往下一格是下星期；整年的格子是直的，往右一格才是下星期，左右鍵仍然是前後一天。
  const { active, handlers } = useScrub({ count: days.length, rest, row: 7, locate, onPick: onPick && ((i, by) => onPick(days[i], by)) });
  const on = active === null ? null : days[active];

  const name = (date: string) => t('ui.chart.day', { month: Number(date.slice(5, 7)), day: Number(date.slice(8)), week: t(`ui.chart.week.${WEEK[new Date(`${date}T00:00:00Z`).getUTCDay()]}`) });
  const says = (date: string) => (has(date) ? show(amounts[date]) : t(date > today ? 'ui.chart.notYet' : income ? 'ui.chart.noIncome' : 'ui.chart.noSpend'));
  const table: TableData = {
    caption: t(income ? 'ui.chart.dailyIncomeTable' : 'ui.chart.dailyTable'), head: [t('ui.chart.date'), t('ui.chart.amount')],
    rows: [...spent].reverse().map((d) => ({ key: d, cells: [monthly ? name(d) : d.replaceAll('-', '/'), show(amounts[d])] })),
  };
  const most = spent.reduce<string | null>((a, b) => (a === null || amounts[b] > amounts[a] ? b : a), null);
  const summary = most ? t(income ? 'ui.chart.heatIncomeSummary' : 'ui.chart.heatSummary', { count: spent.length, total: show(total), day: name(most), most: show(amounts[most]) }) : t('ui.chart.empty');
  const tall = monthly ? Math.ceil(cells.length / 7) * (cellHeight + gap) - gap : blocks * blockHeight;
  const slider = {
    role: 'slider', tabIndex: 0, 'aria-label': summary, 'aria-valuemin': 1, 'aria-valuemax': days.length, 'aria-valuenow': (active ?? rest) + 1,
    'aria-valuetext': `${name(days[active ?? rest])}，${says(days[active ?? rest])}`, 'data-pick': onPick ? '' : undefined, ...handlers,
  } as const;
  const tone = (date: string) => ({ 'data-level': level.get(date), 'data-today': date === today ? '' : undefined, 'data-later': date > today ? '' : undefined, 'data-on': date === (on ?? selected) ? '' : undefined });

  return (
    <div ref={ref} className={styles.root} data-tone={kind}>
      {/* 沒有花錢的月曆仍然照畫，只把上面的文字改成沒有支出。 */}
      <ChartFrame
        {...props} count={1} size={tall || 200} table={spent.length ? table : null}
        readout={<Readout title={on ? name(on) : t('ui.chart.total')} items={on ? [{ value: says(on) }] : spent.length ? [{ value: show(total) }] : []} note={on ? undefined : spent.length ? t(income ? 'ui.chart.incomeDays' : 'ui.chart.spentDays', { count: spent.length }) : props.emptyText ?? t(income ? 'ui.chart.noIncomeYet' : 'ui.chart.noSpendYet')} />}
        legend={!monthly && <p className={styles.scale} aria-hidden="true">{t('ui.chart.less')}{Array.from({ length: HEAT_LEVELS + 1 }, (_, i) => <i key={i} data-level={i} />)}{t('ui.chart.more')}</p>}
      >
        {monthly ? (
          <div className={styles.calendar}>
            <div className={styles.weekdays} aria-hidden="true">{week.map((w) => <span key={w}>{w}</span>)}</div>
            <div className={styles.days} style={{ gridAutoRows: cellHeight }} {...slider}>
              {cells.slice(lead).map((date, i) => date && <span key={date} aria-hidden="true" style={i ? undefined : { gridColumnStart: lead + 1 }} {...tone(date)}>{Number(date.slice(8))}</span>)}
            </div>
          </div>
        ) : (
          <div className={styles.year} style={{ height: tall }} {...slider}>
            {width > 0 && (
              <svg width={width} height={tall} aria-hidden="true" className={styles.svg}>
                {Array.from({ length: blocks }, (_, b) => [0, 2, 4].map((row) => <text key={`${b}${row}`} x="0" y={b * blockHeight + head + row * step + size / 2} dy=".35em">{week[row]}</text>))}
                {columns.map((column, at) => {
                  const { x, y } = place(at), first = column.find((d) => d?.endsWith('-01')) ?? (at === 0 && Number(from.slice(8)) < 15 ? from : null);
                  const label = first && t('ui.chart.month', { month: Number(first.slice(5, 7)) });
                  return (
                    <g key={at}>
                      {label && <text x={at % perBlock < perBlock - 1 ? x : x + size} y={y - 8 * zoom} textAnchor={at % perBlock < perBlock - 1 ? 'start' : 'end'}>{label}</text>}
                      {column.map((date, row) => date && <rect key={date} x={x} y={y + row * step} width={size} height={size} rx={Math.min(4, size / 3)} data-date={date} {...tone(date)} />)}
                    </g>
                  );
                })}
              </svg>
            )}
          </div>
        )}
      </ChartFrame>
    </div>
  );
}
