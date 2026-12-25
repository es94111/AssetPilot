import type { Names, Tx } from './model';
import type { DayTotals } from './useTransactionList';

/** 表格與手機清單共用的內容。 */
export type ListProps = {
  rows: Tx[];
  days: DayTotals;
  today: string;
  /** 依金額排序時不分日期。 */
  grouped: boolean;
  /** 只看一個帳戶：轉帳的金額要加正負號。 */
  signed: boolean;
  nameOf: (tx: Tx) => Names;
  openId: string | null;
  selected: ReadonlyMap<string, Tx>;
  canWrite: boolean;
  onOpen: (id: string) => void;
  onToggle: (tx: Tx) => void;
  onToggleAll: () => void;
};

export function groupByDay(rows: Tx[]) {
  const days: { date: string; rows: Tx[] }[] = [];
  for (const tx of rows) {
    const last = days[days.length - 1];
    if (last?.date === tx.date) last.rows.push(tx);
    else days.push({ date: tx.date, rows: [tx] });
  }
  return days;
}
