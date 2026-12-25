import { bySeverity, budgetPace, isFixedName, type Pace, type Phase } from '@/lib/budgetPlan';
import { budgetTotals } from '@/lib/budgetTotals';
import { pendingBetween, perMonth, postedInMonth } from '@/lib/recurringSchedule';
import type { HomeData } from '@/types/api';

export interface Category { id: string; name: string; type: string; parentId?: string | null; color?: string | null }
export interface Budget { id: string; categoryId: string | null; yearMonth: string; amount: number; used: number; updatedAt: number | null }
export interface Rule {
  id: string; type: string; amount: number; /** 原幣金額，到小數第 2 位。 */ originalAmount: number; categoryId: string | null; accountId: string | null; frequency: string; startDate: string;
  note: string; isActive: boolean; lastGenerated: string | null; fxFee: number; excludeFromStats: boolean; needsAttention: boolean; nextDate: string | null; updatedAt?: number | null;
}

export interface FixedItem { id: string; title: string; date: string; amount: number; categoryId: string | null }
export interface Row {
  key: string;
  budget: Budget;
  category: Category | null;
  name: string;
  parent: Category | null;
  /** 父分類也設了預算，這一列已經算在裡面。 */
  inside: boolean;
  amount: number;
  pace: Pace;
  posted: number;
  pending: FixedItem[];
}
export interface Loose { categoryId: string | null; name: string; color: string; amount: number; previous: number; partly: boolean }

const ruleAmount = (rule: Rule) => Math.round(Number(rule.amount) || 0) + Math.max(0, Math.round(Number(rule.fxFee) || 0));
/** 會影響預算的固定支出。停住的不會入帳，所以不算。 */
const counts = (rule: Rule) => rule.type === 'expense' && !rule.excludeFromStats;

export const phaseOf = (yearMonth: string, today: string): Phase => {
  const now = today.slice(0, 7);
  return yearMonth === now ? 'current' : yearMonth < now ? 'past' : 'future';
};

/** 這個月還沒入帳的固定支出，依日期排。和首頁「固定支出先留」的算法相同。 */
export function fixedAhead(rules: readonly Rule[], yearMonth: string, nameOf: (rule: Rule) => string): FixedItem[] {
  return rules.filter((rule) => counts(rule) && rule.isActive && !rule.needsAttention)
    .flatMap((rule) => pendingBetween(rule, `${yearMonth}-01`, `${yearMonth}-31`, 31).map((date) => ({ id: rule.id, title: nameOf(rule), date, amount: ruleAmount(rule), categoryId: rule.categoryId })))
    .sort((a, b) => a.date.localeCompare(b.date));
}

export interface Input { yearMonth: string; today: string; days: number; budgets: readonly Budget[]; categories: readonly Category[]; rules: readonly Rule[]; ahead: readonly FixedItem[] }

/** 每個分類一列。同一個父分類底下的子分類跟在父分類後面。 */
export function budgetRows({ yearMonth, today, days, budgets, categories, rules, ahead }: Input): Row[] {
  const byId = new Map(categories.map((category) => [category.id, category]));
  const budgeted = new Set(budgets.map((budget) => budget.categoryId ?? ''));
  const phase = phaseOf(yearMonth, today);
  const rows = budgets.filter((budget) => budget.categoryId).map((budget): Row => {
    const category = byId.get(budget.categoryId!) ?? null;
    const parent = category?.parentId ? byId.get(category.parentId) ?? null : null;
    const mine = (id: string | null) => id !== null && (id === budget.categoryId || byId.get(id)?.parentId === budget.categoryId);
    const pending = phase === 'past' ? [] : ahead.filter((item) => mine(item.categoryId));
    let posted = 0, fixedPosted = 0;
    for (const rule of rules) if (counts(rule) && mine(rule.categoryId)) {
      const times = postedInMonth(rule, yearMonth);
      posted += times;
      fixedPosted += times * ruleAmount(rule);
    }
    const amount = Number(budget.amount) || 0, used = Number(budget.used) || 0;
    return {
      key: budget.id, budget, category, parent, name: category?.name ?? '', inside: Boolean(parent && budgeted.has(parent.id)), amount, posted, pending,
      pace: budgetPace({
        amount, used, phase, day: Number(today.slice(8, 10)), days, fixedPosted: Math.min(used, fixedPosted), fixedLeft: pending.reduce((sum, item) => sum + item.amount, 0),
        named: isFixedName(category?.name ?? ''),
      }),
    };
  });
  const top = rows.filter((row) => !row.inside).sort(bySeverity);
  return top.flatMap((row) => [row, ...rows.filter((child) => child.inside && child.parent?.id === row.category?.id).sort(bySeverity)]);
}

/** 只設了分類預算時的主數字：把各分類加起來，父分類已經包含子分類。 */
export function categoryOnly(rows: readonly Row[], budgets: readonly Budget[], categories: readonly Category[], daysLeft: number) {
  const { amount, used } = budgetTotals(budgets, categories);
  const fixedLeft = rows.filter((row) => !row.inside).reduce((sum, row) => sum + row.pending.reduce((all, item) => all + item.amount, 0), 0);
  const left = amount - used - fixedLeft;
  return { total: amount, used, fixedLeft, left, perDay: daysLeft > 0 && left >= 0 ? Math.round(left / daysLeft / 10) * 10 : null };
}

/** 有花錢、但沒有設預算的分類。只有子分類設了預算時，寫剩下的部分。 */
export function looseSpending(home: HomeData, budgets: readonly Budget[], categories: readonly Category[]): Loose[] {
  const byId = new Map(categories.map((category) => [category.id, category]));
  const own = new Set(budgets.map((budget) => budget.categoryId));
  const covered = new Map<string, number>();
  for (const budget of budgets) {
    const parent = budget.categoryId ? byId.get(budget.categoryId)?.parentId : null;
    if (parent) covered.set(parent, (covered.get(parent) ?? 0) + (Number(budget.used) || 0));
  }
  return home.categories.filter((category) => category.categoryId === null || !own.has(category.categoryId)).map((category) => {
    const inside = category.categoryId ? covered.get(category.categoryId) : undefined;
    return { ...category, amount: Math.round((category.amount - (inside ?? 0)) * 100) / 100, partly: inside !== undefined };
  }).filter((category) => category.amount > 0).sort((a, b) => b.amount - a.amount);
}

/** 每個分類平均每月的固定支出，父分類包含子分類，空字串是全部。設定預算時不能比它少。 */
export function fixedMonthly(rules: readonly Rule[], categories: readonly Category[]): Map<string, number> {
  const parents = new Map(categories.map((category) => [category.id, category.parentId ?? '']));
  const sums = new Map<string, number>();
  for (const rule of rules) if (counts(rule) && rule.isActive && !rule.needsAttention) {
    for (const id of new Set(['', rule.categoryId ?? '', parents.get(rule.categoryId ?? '') ?? ''])) sums.set(id, (sums.get(id) ?? 0) + perMonth(ruleAmount(rule), rule.frequency));
  }
  return sums;
}
