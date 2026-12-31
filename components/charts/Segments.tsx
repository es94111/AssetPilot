'use client';

import { useMemo, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { topSegments, type Segment, type SegmentItem } from '@/lib/chartScale';
import { CATEGORY_COLORS } from '@/lib/generated/design';
import { ChartFrame, Readout, type ChartProps, type TableData } from './ChartFrame';
import { formatTiny, MASK } from './format';
import { useBox, useEntrance, useScrub } from './hooks';
import styles from './charts.module.css';

export type { Segment, SegmentItem } from '@/lib/chartScale';

/** 前五名＋其他。橫條和清單請用同一份結果，顏色與順序才會一致。 */
export const rankSegments = (items: readonly SegmentItem[]): Segment[] => topSegments(items, { palette: CATEGORY_COLORS, otherColor: 'var(--cat-other)' });

export interface SegmentsProps extends Omit<ChartProps, 'height'> {
  /** 全部的分類或持股，順序不拘，元件會自己排序與合併。 */
  items: readonly SegmentItem[];
  /** 這張圖的名稱，給報讀軟體，例如「12 月支出分類」。 */
  name: string;
  /** 金額的幣別，預設台幣。 */
  currency?: string;
  /** 下面接內建的排序清單。設 false 時只畫橫條，頁面用 rankSegments() 自己排清單。預設 true。 */
  list?: boolean;
  /** 合併的那一項怎麼說，預設「其他 3 類」。 */
  others?: (count: number) => string;
  /** 點一列時呼叫。「其他」會帶合併的項目。 */
  onPick?: (segment: Segment) => void;
}

const percent = (share: number) => `${(share * 100).toFixed(share < 0.0995 ? 1 : 0)}%`;

/** 分段橫條：支出分類、持股分布。最多前五名加「其他」，不用圓餅。 */
export function Segments(props: SegmentsProps) {
  const { items, name, list = true, hidden = false, onPick, currency, others } = props;
  const { t } = useT();
  const { ref, width } = useBox<HTMLDivElement>();
  const entering = useEntrance((props.state ?? 'ready') === 'ready' && width > 0);
  const [hover, setHover] = useState<number | null>(null);
  const segments = useMemo(() => rankSegments(items), [items]);
  const title = (s: Segment) => (s.id === 'other' && s.merged.length ? others?.(s.merged.length) ?? t('ui.chart.other', { count: s.merged.length }) : s.name);
  const show = (value: number) => (hidden ? MASK : formatTiny(value, currency));
  const total = segments.reduce((sum, s) => sum + s.amount, 0);
  const only = segments.length === 1;

  const { active, handlers } = useScrub({
    count: segments.length, rest: 0, onPick: onPick && ((i) => onPick(segments[i])),
    locate: (px) => {
      let end = 0;
      for (const [i, s] of segments.entries()) if (px <= (end += s.share * width)) return i;
      return segments.length - 1;
    },
  });
  const at = active ?? hover, now = at === null ? null : segments[at];
  const table: TableData = {
    caption: name, head: [t('ui.chart.item'), t('ui.chart.amount'), t('ui.chart.share')],
    rows: segments.flatMap((s) => (s.merged.length ? s.merged : [s]).map((item) => ({ key: item.id, cells: [item.name, show(item.amount), percent(item.amount / total)] }))),
  };
  const speak = (s: Segment) => `${title(s)}，${show(s.amount)}，${percent(s.share)}`;

  return (
    <div ref={ref} className={styles.root}>
      <ChartFrame
        {...props} count={segments.length} size={list ? 180 : 60} table={table}
        conclusion={props.conclusion ?? (only ? t('ui.chart.onlyOne', { name: title(segments[0]) }) : undefined)}
        readout={<Readout title={now ? title(now) : t('ui.chart.total')} items={[{ value: show(now ? now.amount : total) }, ...(now ? [{ value: percent(now.share), tone: 'soft' as const }] : [])]} />}
      >
        {!only && (
          <div
            className={styles.segments} data-entering={entering || undefined} role="slider" tabIndex={0} data-pick={onPick ? '' : undefined}
            aria-label={`${name}，${segments.map(speak).join('；')}`} aria-valuemin={1} aria-valuemax={Math.max(1, segments.length)} aria-valuenow={(at ?? 0) + 1} aria-valuetext={segments.length ? speak(segments[at ?? 0]) : ''} {...handlers}
          >
            {segments.map((s, i) => <i key={s.id} style={{ flexGrow: s.share, background: s.color }} data-dim={at !== null && at !== i ? '' : undefined} />)}
          </div>
        )}
        {list && (
          <ol className={styles.ranking}>
            {segments.map((s, i) => {
              const row = <><i style={{ background: s.color }} /><span>{title(s)}</span><small>{percent(s.share)}</small><b>{show(s.amount)}</b></>;
              const enter = { onPointerEnter: () => setHover(i), onPointerLeave: () => setHover(null) };
              return <li key={s.id} data-on={at === i ? '' : undefined} {...enter}>{onPick ? <button type="button" onClick={() => onPick(s)}>{row}</button> : <div>{row}</div>}</li>;
            })}
          </ol>
        )}
      </ChartFrame>
    </div>
  );
}
