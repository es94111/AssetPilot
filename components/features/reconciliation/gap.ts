import type { ReconciliationDiffRow } from '@/lib/reconciliationUi';

export type DiffItem = ReconciliationDiffRow & { direction?: 'debit' | 'credit' };
/** added：已經補記。fixed：帳上那一筆已經改好或刪掉。known：看過了，沒問題。 */
export type Mark = 'added' | 'fixed' | 'known';
export type Marks = Record<string, Mark>;
/** 補記以後帳上真正的幣別與金額。 */
export interface Booked { currency: string; amount: number }
export type BookedItems = Record<string, Booked>;

/** 進來的錢是正的，出去的是負的。 */
export const signed = (amount: number, item: Pick<DiffItem, 'direction'>) => (item.direction === 'credit' ? 1 : -1) * Number(amount || 0);
const cents = (value: number) => Math.round(value * 100);

/** 這一筆讓帳上比銀行多了多少。負的是少。 */
export function effect(item: DiffItem): number {
  if (item.kind === 'ledger_only') return signed(item.ledgerAmount, item);
  if (item.kind === 'statement_only') return -signed(item.statementAmount, item);
  return signed(item.ledgerAmount, item) - signed(item.statementAmount, item);
}

/** 補記的那一筆讓帳上比銀行多了多少。台幣只記整數，所以可能差幾角。外幣和台幣不能相減，不算。 */
export const leftover = (item: DiffItem, booked?: Booked) => (booked?.currency === 'TWD' ? (cents(signed(booked.amount, item)) - cents(signed(item.statementAmount, item))) / 100 : 0);

/**
 * 伺服器配對時前後多看幾天，所以帳上會多出明細期間以外的交易。它們本來就不會在這份明細裡，不能算成差異。
 */
export function splitByPeriod(items: readonly DiffItem[], start: string, end: string) {
  const outside = (item: DiffItem) => item.kind === 'ledger_only' && !!start && !!end && (item.date < start || item.date > end);
  return { inside: items.filter((item) => !outside(item)), outside: items.filter(outside) };
}

export interface Summary {
  /** 帳上比銀行多多少，負的是少。改好的不算，補記的只算取整數差的那一點。 */
  gap: number;
  /** 其中幾筆你標示過沒問題。 */
  known: number;
  handled: number;
  total: number;
}
export function summarize(items: readonly DiffItem[], marks: Marks, booked: BookedItems = {}): Summary {
  let gap = 0;
  let known = 0;
  let handled = 0;
  for (const item of items) {
    const mark = marks[item.id];
    if (mark) handled += 1;
    if (mark === 'known') known += 1;
    if (mark === 'added') gap += cents(leftover(item, booked[item.id]));
    else if (mark !== 'fixed') gap += cents(effect(item));
  }
  return { gap: gap / 100, known, handled, total: items.length };
}

/** 日期由新到舊，同一天金額大的在前面。處理過的留在原位，按了標示以後才不會跳走。 */
export function inOrder(items: readonly DiffItem[]): DiffItem[] {
  return [...items].sort((a, b) => (a.date === b.date ? Math.abs(effect(b)) - Math.abs(effect(a)) : a.date < b.date ? 1 : -1));
}

/** 去改過的那一筆，現在帳上的樣子還算不算差異。tx 是 null 表示已經刪掉。 */
export function isFixed(item: DiffItem, tx: { amount: number | string; date: string; accountId?: string | null } | null, session: { accountId?: string | null; periodStart: string; periodEnd: string }): boolean {
  if (!tx) return item.kind === 'ledger_only';
  if (item.kind === 'amount_mismatch') return cents(Number(tx.amount)) === cents(item.statementAmount);
  return (!!session.accountId && tx.accountId !== session.accountId) || (!!session.periodStart && tx.date < session.periodStart) || (!!session.periodEnd && tx.date > session.periodEnd);
}

/** 金額剛好等於整個差額的那一筆，多半就是答案。只有一筆時才說。 */
export function culprit(items: readonly DiffItem[], marks: Marks, booked: BookedItems = {}): string | null {
  const { gap } = summarize(items, marks, booked);
  if (!cents(gap)) return null;
  const open = items.filter((item) => !marks[item.id] && cents(effect(item)) === cents(gap));
  return open.length === 1 && items.filter((item) => !marks[item.id]).length > 1 ? open[0].id : null;
}
