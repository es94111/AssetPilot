'use client';

import { ChartNoAxesColumn, Table2 } from 'lucide-react';
import { useState, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { textWidth } from '@/lib/chartScale';
import { formatMoney, MASK } from './format';
import { useLate } from './hooks';
import styles from './charts.module.css';

/** 每張圖都有的參數。 */
export interface ChartProps {
  /**
   * 圖上方的一句結論。句子裡有金額時請傳函式，用參數寫金額，隱藏金額時才會一起遮住：
   * `(money) => \`比上月底多 ${money(42180)}\``
   */
  conclusion?: string | ((money: (value: number) => string) => string);
  /** 隱藏金額。座標、數值、表格、報讀文字都改成五個點。整合時接全站設定。 */
  hidden?: boolean;
  /** loading：第一次讀取，顯示骨架。error：讀取失敗，和沒有資料分開。預設 ready。 */
  state?: 'ready' | 'loading' | 'error';
  /** 已經有舊圖、正在更新。舊圖留著，旁邊寫「更新中」。 */
  updating?: boolean;
  /** 讀取失敗時「再試一次」要做的事。沒有給就不顯示按鈕。 */
  onRetry?: () => void;
  /** 沒有資料時的說明，例如「這段期間沒有支出」。 */
  emptyText?: string;
  /** 沒有資料時的按鈕，例如「記一筆」。 */
  emptyAction?: ReactNode;
  /** 圖的高度（px），不給就依寬度決定。字級放大時會自動加高。 */
  height?: number;
}

export interface TableData {
  caption: string;
  head: string[];
  rows: { key: string; cells: string[] }[];
}

/** 固定在圖上方的數值，不跟著手指跑，也不會改變高度。 */
export interface ReadoutItem { label?: string; value: string; tone?: 'main' | 'soft' | 'income' | 'warn'; color?: string }
export function Readout({ title, items, note, tall }: { title: string; items: ReadoutItem[]; note?: string; /** 固定兩行：標題一行、數字一行。 */ tall?: boolean }) {
  return (
    <p className={styles.readout} data-tall={tall || undefined} aria-hidden="true">
      <b className={styles.when}>{title}</b>
      {items.map((item, i) => (
        <span key={i} data-tone={item.tone}>
          {item.color && <i className={styles.swatch} style={{ background: item.color }} />}
          {item.label && `${item.label} `}<b>{item.value}</b>
        </span>
      ))}
      {note && <span>{note}</span>}
    </p>
  );
}

export function DataTable({ data, height }: { data: TableData; height?: number }) {
  return (
    <div className={styles.tableBox} style={{ maxHeight: height }} tabIndex={0} role="region" aria-label={data.caption}>
      <table className={styles.table}>
        <caption className="sr-only">{data.caption}</caption>
        <thead><tr>{data.head.map((text) => <th key={text} scope="col">{text}</th>)}</tr></thead>
        <tbody>
          {data.rows.map(({ key, cells }) => (
            <tr key={key}>{cells.map((text, i) => (i ? <td key={i}>{text}</td> : <th key={i} scope="row">{text}</th>))}</tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

export function TableToggle({ on, onChange, small = false }: { on: boolean; onChange: (on: boolean) => void; small?: boolean }) {
  const { t } = useT();
  const text = t(on ? 'ui.chart.showChart' : 'ui.chart.showTable');
  const Icon = on ? ChartNoAxesColumn : Table2;
  return (
    <button type="button" className={styles.toggle} aria-label={text} title={small ? text : undefined} onClick={() => onChange(!on)}>
      <Icon className={styles.icon} strokeWidth={1.75} aria-hidden="true" />{!small && <span>{text}</span>}
    </button>
  );
}

interface FrameProps extends ChartProps {
  /** 資料筆數：0 會顯示沒有資料。 */
  count: number;
  /** 圖的實際高度，三種狀態共用同一個高度，切換時版面不會跳。 */
  size: number;
  readout?: ReactNode;
  table: TableData | null;
  legend?: ReactNode;
  /** 圖下方的補充，例如只有一筆時的說明。 */
  note?: string;
  children: ReactNode;
}

/** 數值那一行放不放得下。放不下時整張圖的數值都改用「萬」，拖曳時高度才不會變。 */
export const fitsLine = (rows: readonly (readonly { label?: string; value: string }[])[], width: number, zoom: number) =>
  rows.every((row) => row.reduce((sum, item) => sum + textWidth(`${item.label ?? ''} ${item.value}`, 15 * zoom) + 14 * zoom, 0) <= width);

/** 圖的外框：結論、數值、圖或表格，以及讀取中、沒有資料、讀取失敗。 */
export function ChartFrame({ conclusion, hidden, state = 'ready', updating, onRetry, emptyText, emptyAction, count, size, readout, table, legend, note, children }: FrameProps) {
  const { t } = useT();
  const [asTable, setAsTable] = useState(false);
  const late = useLate(state === 'loading');
  const ready = state === 'ready' && count > 0;
  const say = typeof conclusion === 'function' ? conclusion((value) => (hidden ? MASK : formatMoney(value))) : conclusion;
  const showTable = ready && asTable && table;
  return (
    <figure className={styles.frame} aria-busy={state === 'loading' || updating || undefined}>
      {say && ready && <figcaption className={styles.say}>{say}</figcaption>}
      {ready && (
        <div className={styles.bar}>
          {showTable ? <span /> : readout}
          <span className={styles.tools}>
            {updating && <span className={styles.updating} role="status">{t('ui.chart.updating')}</span>}
            {table && <TableToggle on={asTable} onChange={setAsTable} />}
          </span>
        </div>
      )}
      {ready && (showTable ? <DataTable data={table} height={size + 28} /> : <>{children}{legend}{note && <p className={styles.note}>{note}</p>}</>)}
      {state === 'loading' && (
        <div className={styles.blank} style={{ height: size }} data-late={late || undefined}>
          <span className="sr-only" role="status">{t('ui.chart.loading')}</span>
          <i /><i /><i /><i />
        </div>
      )}
      {state === 'error' && (
        <div className={styles.blank} style={{ minHeight: size }} data-late role="alert">
          <p><b>{t('ui.chart.errorTitle')}</b>{t('ui.chart.errorBody')}</p>
          {onRetry && <button type="button" className={styles.retry} onClick={onRetry}>{t('ui.chart.retry')}</button>}
        </div>
      )}
      {state === 'ready' && count === 0 && (
        <div className={styles.blank} style={{ minHeight: size }} data-late data-empty>
          <i /><i /><i /><i />
          <p>{emptyText ?? t('ui.chart.empty')}</p>{emptyAction}
        </div>
      )}
    </figure>
  );
}
