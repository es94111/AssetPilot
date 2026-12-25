'use client';

import type { ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Card } from '@/components/ui/Card';
import { cn } from '@/lib/utils';
import type { Month } from './records';
import styles from './tabs.module.css';

export function useMonthName(today: string) {
  const { t } = useT();
  return (id: string) => {
    const [year, month] = id.split('-').map(Number);
    return year === Number(today.slice(0, 4)) ? t('ui.invest.list.month', { month }) : t('ui.invest.list.yearMonth', { year, month });
  };
}

/** 依月份分組，每個月一張卡。row 是一列的內容。欄位名稱只寫在最上面那一張。 */
export function Months<T extends { id: string }>({ months, counts, today, kind, head, inset, row }: {
  months: readonly Month<T>[];
  /** 整個月一共幾筆。換頁時這一頁可能只有一部分。 */
  counts: ReadonlyMap<string, number>;
  today: string; kind: 'trades' | 'dividends'; /** 夠寬時的欄位名稱。 */ head: ReactNode; /** 每一列前面多了勾選，欄位名稱也要往右讓。 */ inset?: boolean; row: (item: T) => ReactNode;
}) {
  const { t } = useT();
  const monthName = useMonthName(today);
  return months.map(({ id, rows }, index) => (
    <section key={id} className={styles.month} aria-labelledby={`month-${id}`}>
      <header className={styles.monthHead}>
        <h2 id={`month-${id}`} className="type-section">{monthName(id)}</h2>
        <span className="type-sub text-text2 tabular-nums">{t('ui.invest.record.count', { count: (counts.get(id) ?? rows.length).toLocaleString('zh-TW') })}</span>
      </header>
      <Card padded={false} className={cn(styles.list, styles[kind])}>
        {index === 0 && <div className={styles.head} data-inset={inset || undefined} aria-hidden="true">{head}</div>}
        <ul className={styles.rows}>{rows.map((item) => <li key={item.id}>{row(item)}</li>)}</ul>
      </Card>
    </section>
  ));
}

export const countMonths = (rows: readonly { date: string }[]) => {
  const counts = new Map<string, number>();
  for (const { date } of rows) counts.set(date.slice(0, 7), (counts.get(date.slice(0, 7)) ?? 0) + 1);
  return counts;
};
/** 12/18，不是今年再加年份。 */
export const shortDay = (date: string, today: string) => `${date.slice(0, 4) === today.slice(0, 4) ? '' : `${date.slice(0, 4)}/`}${Number(date.slice(5, 7))}/${Number(date.slice(8, 10))}`;
