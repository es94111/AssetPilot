// 預算頁的判斷：主數字、每個分類會不會超出、設定預算時的建議金額。
import { routeModel } from './chartRoute';

export type Phase = 'past' | 'current' | 'future';

export interface HeadlineInput {
  current: boolean;
  daysInMonth: number;
  daysLeft: number;
  expense: number;
  daily: readonly number[];
  budget: { total: number; fixedLeft: number; left: number; perDay: number | null } | null;
}
export type Headline =
  | { kind: 'left'; amount: number; perDay: number | null }
  | { kind: 'over' | 'willOver'; amount: number }
  | { kind: 'pastUnder' | 'pastOver'; amount: number }
  | { kind: 'future'; amount: number };

/** 有總預算時的主數字。判斷和首頁共用 routeModel，兩頁才不會寫出不同的數字。 */
export function headline(home: HeadlineInput): Headline | null {
  const { budget, current } = home;
  if (!budget) return null;
  if (!current && home.daysLeft > 0) return budget.left < 0 ? { kind: 'willOver', amount: -budget.left } : { kind: 'future', amount: budget.left };
  const { status, excess } = routeModel({ days: home.daysInMonth, daily: home.daily, previousDaily: [], budget, current });
  if (!current) return status === 'over' || status === 'tight' ? { kind: 'pastOver', amount: excess } : { kind: 'pastUnder', amount: budget.total - home.expense };
  if (status === 'over') return { kind: 'over', amount: excess };
  if (status === 'tight') return { kind: 'willOver', amount: excess };
  return { kind: 'left', amount: budget.left, perDay: budget.perDay };
}

export interface PaceInput {
  amount: number;
  used: number;
  phase: Phase;
  /** 今天是幾號。 */
  day: number;
  days: number;
  /** 這個月已經入帳的固定支出，和還沒入帳的。 */
  fixedPosted: number;
  fixedLeft: number;
  /** 名稱看得出是固定支出，例如房租。 */
  named?: boolean;
}
export interface Pace {
  /**
   * over：已經超出。short：還沒超出，但扣掉還沒付的固定支出就不夠。fast：照這個速度月底會超出。
   * fixed：主要是固定支出，不比進度。done：剛好用完。ok：其他。
   */
  state: 'over' | 'short' | 'fast' | 'fixed' | 'done' | 'ok';
  /** 還剩多少，超出時是負的。 */
  left: number;
  /** over、short、fast 時會超出多少。 */
  excess: number;
  /** 用了百分之幾，超出時會大於 100。 */
  percent: number;
  /** 今天在這個月的位置，不比進度時沒有。 */
  today?: number;
  /** 過了幾天，看得出速度了。 */
  steady?: boolean;
}

/** 月初幾天的花費說明不了什麼，從這天起才估月底。 */
const STEADY_DAY = 5;
/** 比平均進度多這麼多才提醒。 */
const SLACK = 0.1;

export function budgetPace({ amount, used, phase, day, days, fixedPosted, fixedLeft, named }: PaceInput): Pace {
  const left = amount - used, ratio = amount > 0 ? used / amount : used > 0 ? Infinity : 0;
  // 只超出一點不能寫 100%，只差一點也不能寫 100%。
  const percent = !Number.isFinite(ratio) ? 100 : left < 0 ? Math.max(101, Math.round(ratio * 100)) : left > 0 ? Math.min(99, Math.round(ratio * 100)) : Math.round(ratio * 100);
  const base = { left, percent, excess: 0 };
  if (left < 0) return { ...base, state: 'over', excess: -left };
  if (phase === 'past') return { ...base, state: left === 0 ? 'done' : 'ok' };
  if (left < fixedLeft) return { ...base, state: 'short', excess: fixedLeft - left };
  if (left === 0) return { ...base, state: 'done' };
  if (named || fixedPosted + fixedLeft >= amount * 0.7) return { ...base, state: 'fixed' };
  if (phase === 'future') return { ...base, state: 'ok' };
  const today = Math.min(1, day / days);
  const loose = Math.max(0, used - fixedPosted);
  const end = fixedPosted + fixedLeft + (loose / day) * days;
  const fast = day >= STEADY_DAY && day < days && ratio > today + SLACK && Math.round(end) > amount;
  return { ...base, today, steady: day >= STEADY_DAY, state: fast ? 'fast' : 'ok', excess: fast ? Math.round(end - amount) : 0 };
}

const FIXED_NAME = /房租|房貸|租金|保險|保費|車貸|學貸|貸款|管理費/;
export const isFixedName = (name: string) => FIXED_NAME.test(name);

const ORDER: Record<Pace['state'], number> = { over: 0, short: 1, fast: 2, ok: 3, done: 3, fixed: 4 };
/** 需要看的排前面，固定支出排最後，其他預算大的在前。 */
export const bySeverity = (a: { pace: Pace; amount: number }, b: { pace: Pace; amount: number }) =>
  ORDER[a.pace.state] - ORDER[b.pace.state] || b.amount - a.amount;

/** 建議金額：四捨五入到百位，小於 100 的到十位。沒有花過是 0。 */
export function roundSuggestion(value: number): number {
  if (!(value > 0)) return 0;
  const step = value < 100 ? 10 : 100;
  return Math.max(step, Math.round(value / step) * step);
}

/** 取中間的月份，一次性的大筆不會拉高建議。兩個月時是平均。 */
export function usualSpend(months: readonly number[]): number {
  if (!months.length) return 0;
  const sorted = [...months].sort((a, b) => a - b), mid = sorted.length >> 1;
  return sorted.length % 2 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
}

export function shiftMonth(yearMonth: string, by: number): string {
  const [year, month] = yearMonth.split('-').map(Number);
  const index = year * 12 + month - 1 + by;
  return `${Math.floor(index / 12)}-${String((index % 12) + 1).padStart(2, '0')}`;
}

export interface BudgetRow { id: string; categoryId: string | null; amount: number; updatedAt?: number | null }
export interface BudgetChange { kind: 'create' | 'update' | 'remove'; categoryId: string | null; amount: number; before: number; id?: string }

/** 目前的預算要改成 wanted（鍵是分類，總預算用空字串，0 代表不設），還差哪些步驟。沒變的不送，重做一次也不會多設。 */
export function budgetChanges(existing: readonly BudgetRow[], wanted: ReadonlyMap<string, number>): BudgetChange[] {
  const changes: BudgetChange[] = [];
  const rows = new Map(existing.map((row) => [row.categoryId ?? '', row]));
  for (const [key, amount] of wanted) {
    const row = rows.get(key), categoryId = key || null;
    if (!row && amount > 0) changes.push({ kind: 'create', categoryId, amount, before: 0 });
    else if (row && amount > 0 && Number(row.amount) !== amount) changes.push({ kind: 'update', categoryId, amount, before: Number(row.amount), id: row.id });
    else if (row && !(amount > 0)) changes.push({ kind: 'remove', categoryId, amount: 0, before: Number(row.amount), id: row.id });
  }
  return changes;
}
