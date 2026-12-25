'use client';

import { useState, type CSSProperties } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { DataTable, TableToggle } from './ChartFrame';
import { formatTiny, MASK } from './format';
import { useEntrance } from './hooks';
import styles from './charts.module.css';

export interface DeltaItem { id: string; name: string; before: number; after: number; change: number }
export interface DeltasProps {
  /** 要列出的項目，照給的順序。建議先依變化大小排好，最多 6 項。 */
  items: readonly DeltaItem[];
  /** 和哪一段比，寫在表格的欄名，例如「上月同期」。 */
  before: string;
  /** 變多的顏色，變少的是同一色的框線。支出 var(--expense-chart)、收入 var(--income)。 */
  color: string;
  currency?: string;
  hidden?: boolean;
}

/** 增減長條：中間是 0，往右是變多，往左是變少。每一列都直接寫出多或少多少，不用移到圖上才看得到。 */
export function Deltas({ items, before, color, currency, hidden = false }: DeltasProps) {
  const { t } = useT();
  const entering = useEntrance();
  const [asTable, setAsTable] = useState(false);
  const say = (value: number) => (hidden ? MASK : formatTiny(value, currency));
  const text = (change: number) => t(change > 0 ? 'ui.chart.changeMore' : change < 0 ? 'ui.chart.changeLess' : 'ui.chart.changeSame', { amount: say(Math.abs(change)) });
  const up = Math.max(0, ...items.map(({ change }) => change)), down = Math.max(0, ...items.map(({ change }) => -change));
  const span = up + down || 1, zero = (down / span) * 100;
  return (
    <div className={`${styles.root} ${styles.deltas}`}>
      <div className={styles.deltaTools}><TableToggle on={asTable} onChange={setAsTable} small /></div>
      {asTable ? (
        <DataTable data={{
          caption: t('ui.chart.changeTable', { before: /^\d/.test(before) ? ` ${before}` : before }), head: [t('ui.chart.item'), before, t('ui.chart.now'), t('ui.chart.change')],
          rows: items.map((item) => ({ key: item.id, cells: [item.name, say(item.before), say(item.after), text(item.change)] })),
        }} />
      ) : (
        <ul data-entering={entering || undefined}>
          {items.map(({ id, name, change }) => {
            const size = (Math.abs(change) / span) * 100;
            return (
              <li key={id}>
                <span>{name}</span><b>{text(change)}</b>
                <i aria-hidden="true" style={{ '--zero': `${zero}%` } as CSSProperties}>
                  {change !== 0 && <i data-less={change < 0 || undefined} style={{ left: `${change < 0 ? zero - size : zero}%`, width: `${size}%`, color }} />}
                </i>
              </li>
            );
          })}
        </ul>
      )}
    </div>
  );
}
