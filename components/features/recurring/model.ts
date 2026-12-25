import { daysApart, perMonth, pendingBetween } from '@/lib/recurringSchedule';
import type { Category, Rule as BudgetRule } from '../budget/model';

export interface Rule extends BudgetRule { currency: string; fxRate: number }
export interface Account { id: string; name: string; currency?: string | null; category?: string | null; overseasFeeRate?: number | string | null; isActive?: boolean | null }
export interface Suggestion {
  signature: string; type: string; amount: number; suggestedAmount?: number; currency?: string; fxRate?: number | string; categoryId?: string | null; categoryName?: string | null;
  accountId?: string | null; accountName?: string | null; frequency: string; suggestedStartDate?: string; sampleNote?: string; occurrences: number; lastDate: string; confidence: number;
}
export type { Category };

/** stopped：分類或帳戶不能用了，停止記帳。missed：日期過了還沒入帳。 */
export type Group = 'stopped' | 'missed' | 'soon' | 'later' | 'paused';
export type Problem = 'category' | 'account' | 'card' | 'unknown';

export interface Item {
  rule: Rule;
  group: Group;
  name: string;
  category: Category | null;
  parent: Category | null;
  account: Account | null;
  /** 帳上會多出來的台幣金額，包含海外刷卡手續費，和首頁相同。 */
  amount: number;
  /** 外幣原本的金額。 */
  original: number | null;
  next: string;
  /** 到今天為止還沒入帳的日期。 */
  missed: string[];
  problem?: Problem;
}

export const SOON_DAYS = 7;

export function describe(rules: readonly Rule[], categories: readonly Category[], accounts: readonly Account[], today: string, fallback: (type: string) => string): Item[] {
  const byId = new Map(categories.map((category) => [category.id, category])), places = new Map(accounts.map((account) => [account.id, account]));
  return rules.map((rule): Item => {
    const category = byId.get(rule.categoryId ?? '') ?? null, account = places.get(rule.accountId ?? '') ?? null;
    const next = rule.nextDate ?? '', missed = rule.isActive || rule.needsAttention ? pendingBetween(rule, '', today) : [];
    const group: Group = !rule.isActive ? 'paused' : rule.needsAttention ? 'stopped' : next && next < today ? 'missed' : next && daysApart(today, next) <= SOON_DAYS ? 'soon' : 'later';
    const foreign = rule.currency && rule.currency !== 'TWD';
    return {
      rule, group, category, account, next, missed, name: rule.note || category?.name || fallback(rule.type),
      parent: category?.parentId ? byId.get(category.parentId) ?? null : null,
      amount: Number(rule.amount) + (rule.type === 'expense' ? Math.max(0, Math.round(Number(rule.fxFee) || 0)) : 0),
      original: foreign ? rule.originalAmount : null,
      problem: !rule.needsAttention ? undefined : rule.categoryId && !category ? 'category' : rule.accountId && !account ? 'account' : account?.category === 'credit_card' && account.isActive === false ? 'card' : 'unknown',
    };
  }).sort((a, b) => (a.next || '9').localeCompare(b.next || '9') || Number(b.rule.type === 'income') - Number(a.rule.type === 'income') || b.amount - a.amount);
}

/** 表單上看得到的內容，用來看別的地方有沒有改過。手續費自己填的才比，自動算的會跟著金額變。 */
export const ruleContents = (rule: Pick<Rule, 'type' | 'originalAmount' | 'currency' | 'categoryId' | 'accountId' | 'frequency' | 'startDate' | 'note' | 'excludeFromStats'> & { fxRate: number | string; fxFee?: number }, fee: boolean) => [
  rule.type, Number(rule.originalAmount).toFixed(2), rule.currency, Number(rule.fxRate).toFixed(6), rule.categoryId || null, rule.accountId || null, rule.frequency, rule.startDate, rule.note, Boolean(rule.excludeFromStats),
  ...(fee ? [Math.round(Number(rule.fxFee) || 0)] : []),
];

/** 平均每月多少，只算會自動記帳、計入統計的。 */
export function monthly(items: readonly Item[]) {
  const live = items.filter((item) => item.group !== 'paused' && item.group !== 'stopped');
  const sum = (type: string) => Math.round(live.filter((item) => item.rule.type === type && !item.rule.excludeFromStats).reduce((all, item) => all + perMonth(item.amount, item.rule.frequency), 0));
  return { expense: sum('expense'), income: sum('income'), excluded: live.filter((item) => item.rule.excludeFromStats).length };
}

/** 接下來 7 天要付和會進來的每一筆，每天或每週的會有好幾筆。 */
export function nextWeek(items: readonly Item[], today: string, until: string) {
  const out = { count: 0, expense: 0, income: 0 };
  for (const item of items) if (item.group === 'soon') {
    const times = pendingBetween(item.rule, today, until, 10).length;
    out.count += times;
    out[item.rule.type === 'income' ? 'income' : 'expense'] += times * item.amount;
  }
  return out;
}

export interface Values {
  type: string; amount: string; currency: string; rate: string; fee: string; feeEdited: boolean;
  categoryId: string; accountId: string; frequency: string; startDate: string; note: string; excludeFromStats: boolean;
}
export const currencyOf = (account?: { currency?: string | null } | null) => String(account?.currency || 'TWD').toUpperCase();
const plain = (value: number) => (Number.isInteger(value) ? String(value) : value.toFixed(2));

/** 台幣金額與手續費，算法和伺服器相同：先把金額換成整數台幣，再算手續費。 */
export function convert({ type, currency, rate }: Pick<Values, 'type' | 'currency' | 'rate'>, amount: number, account: Account | null) {
  const foreign = currency !== 'TWD', feeRate = type === 'expense' && foreign && account?.category === 'credit_card' ? Number(account.overseasFeeRate) || 0 : 0;
  const twd = Math.round(foreign ? amount * (Number(rate) || 0) : amount);
  return { foreign, feeRate, twd, fee: feeRate > 0 ? Math.max(0, Math.round(twd * feeRate / 100)) : 0 };
}

const EMPTY: Values = { type: 'expense', amount: '', currency: 'TWD', rate: '', fee: '', feeEdited: false, categoryId: '', accountId: '', frequency: 'monthly', startDate: '', note: '', excludeFromStats: false };

export function newValues(today: string, accounts: readonly Account[], defaultCurrency: string): Values {
  const usable = accounts.filter((account) => account.isActive !== false), account = usable.find((item) => currencyOf(item) === defaultCurrency) ?? usable[0];
  return { ...EMPTY, startDate: today, accountId: account?.id ?? '', currency: account ? currencyOf(account) : defaultCurrency };
}

/** 帶入最近一筆的原幣金額與當時的匯率。用台幣金額的話，外幣會再乘一次匯率。 */
export function suggestedValues(from: Suggestion, today: string): Values {
  return {
    ...EMPTY, type: from.type, amount: plain(Number(from.suggestedAmount ?? from.amount)), currency: currencyOf(from), rate: String(from.fxRate || 1), categoryId: from.categoryId ?? '', accountId: from.accountId ?? '',
    frequency: from.frequency, startDate: from.suggestedStartDate || today, note: from.sampleNote ?? '',
  };
}

/** rule.amount 是台幣，外幣要用原幣金額，不然每存一次就多乘一次匯率。 */
export function editValues(rule: Rule, account: Account | null): Values {
  const currency = currencyOf(rule), rate = Number(rule.fxRate) || 1, stored = Math.max(0, Math.round(Number(rule.fxFee) || 0));
  const amount = currency === 'TWD' ? Number(rule.amount) : rule.originalAmount;
  // 和自動算的一樣才跟著金額變，不一樣就是自己填過的。
  const auto = convert({ type: rule.type, currency, rate: String(rate) }, amount, account).fee;
  return {
    type: rule.type, amount: plain(amount), currency, rate: String(rule.fxRate || 1), fee: stored === auto ? '' : String(stored), feeEdited: stored !== auto,
    categoryId: rule.categoryId ?? '', accountId: rule.accountId ?? '', frequency: rule.frequency, startDate: rule.startDate, note: rule.note, excludeFromStats: rule.excludeFromStats,
  };
}
