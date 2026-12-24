type BudgetRow = { amount?: number | string | null; used?: number | string | null; category_id?: string | null; categoryId?: string | null };
type CategoryRow = { id: string; parentId?: string | null };

const categoryOf = (budget: BudgetRow) => budget.category_id || budget.categoryId || '';

/** 沒有指定分類的預算是總預算，已經包含所有分類。 */
export const isTotalBudget = (budget: BudgetRow) => !categoryOf(budget);

/**
 * 整個月的預算與已使用，同一筆支出只算一次。
 * 有總預算時只看總預算。沒有時才把各分類加起來，父分類已經包含子分類，兩個都設時只算父分類。
 */
export function budgetTotals(budgets: readonly BudgetRow[], categories: readonly CategoryRow[] = []) {
  const parents = new Map(categories.map((category) => [category.id, category.parentId || '']));
  const budgeted = new Set(budgets.map(categoryOf));
  const total = budgets.filter(isTotalBudget);
  const counted = total.length > 0 ? total : budgets.filter((budget) => !budgeted.has(parents.get(categoryOf(budget)) || ' '));
  const sum = (key: 'amount' | 'used') => counted.reduce((all, budget) => all + (Number(budget[key]) || 0), 0);
  return { amount: sum('amount'), used: sum('used') };
}

/** 一筆預算的進度。percent 是真正的百分比，bar 是長條的寬度，最多 100。80% 起提醒，超過才算超出。 */
export function budgetProgress(used: number | string | null | undefined, amount: number | string | null | undefined) {
  const spent = Number(used) || 0;
  const limit = Number(amount) || 0;
  const over = spent > limit;
  const ratio = limit > 0 ? (spent / limit) * 100 : 0;
  const percent = over ? Math.max(101, Math.round(ratio)) : Math.round(ratio); // 只超出一點也不能寫成 100%
  return { percent, bar: Math.min(100, percent), status: over ? 'over' as const : ratio >= 80 ? 'near' as const : 'ok' as const };
}
