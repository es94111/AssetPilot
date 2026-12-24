type BudgetRow = { amount?: number | string | null; used?: number | string | null; category_id?: string | null; categoryId?: string | null };

/** 沒有指定分類的預算是總預算，已經包含所有分類。 */
export const isTotalBudget = (budget: BudgetRow) => !(budget.category_id || budget.categoryId);

/**
 * 整個月的預算與已使用。設定了總預算時只看總預算，再加上分類預算會重複計算。
 * 沒有總預算時才把各分類加起來。
 */
export function budgetTotals(budgets: readonly BudgetRow[]) {
  const total = budgets.filter(isTotalBudget);
  const counted = total.length > 0 ? total : budgets;
  const sum = (key: 'amount' | 'used') => counted.reduce((all, budget) => all + (Number(budget[key]) || 0), 0);
  return { amount: sum('amount'), used: sum('used') };
}
