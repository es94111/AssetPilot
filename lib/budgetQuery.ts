// lib/budgetQuery.ts — 預算清單查詢（站內 GET /api/budgets 與公開 API
// GET /api/v1/budgets 共用）：含當月已用金額（used），父分類預算涵蓋子分類
// 交易，排除 exclude_from_stats 的交易，口徑與站內一致。
import { queryAll, queryOne } from './db';

export interface BudgetSummary {
  id: string;
  categoryId: string | null;
  yearMonth: string;
  amount: number;
  used: number;
  createdAt: number | string | null;
  updatedAt: number | string | null;
}

interface BudgetRow {
  id: string;
  category_id: string | null;
  year_month: string;
  amount: number;
  created_at: number | string | null;
  updated_at: number | string | null;
}

export function listBudgets(userId: string, yearMonth = ''): BudgetSummary[] {
  let sql = 'SELECT * FROM budgets WHERE user_id = ?';
  const params: Array<string | number | null> = [userId];
  if (yearMonth) {
    sql += ' AND year_month = ?';
    params.push(yearMonth);
  }
  const rows = queryAll(sql, params) as unknown as BudgetRow[];

  return rows.map((b) => ({
    id: b.id,
    categoryId: b.category_id,
    yearMonth: b.year_month,
    amount: b.amount,
    used: budgetUsed(userId, b.year_month, b.category_id),
    createdAt: b.created_at,
    updatedAt: b.updated_at,
  }));
}

/** 預算已用的金額。網頁、公開 API 與 AI 工具共用，三處的數字才會相同。 */
export function budgetUsed(userId: string, month: string, categoryId: string | null): number {
  let sql =
    "SELECT COALESCE(SUM(COALESCE(NULLIF(twd_amount, 0), amount)),0) AS used FROM transactions WHERE user_id = ? AND type='expense' AND date LIKE ? AND exclude_from_stats = 0";
  const params: Array<string | number | null> = [userId, month + '%'];
  if (categoryId) {
    const cat = queryOne(
      'SELECT parent_id FROM categories WHERE id = ? AND user_id = ?',
      [categoryId, userId],
    ) as { parent_id: string | null } | null;
    const isParent = !cat?.parent_id || cat.parent_id === '';
    if (isParent) {
      const children = queryAll(
        'SELECT id FROM categories WHERE parent_id = ? AND user_id = ?',
        [categoryId, userId],
      ) as unknown as Array<{ id: string }>;
      const allIds = [categoryId, ...children.map((c) => c.id)];
      sql += ` AND category_id IN (${allIds.map(() => '?').join(',')})`;
      params.push(...allIds);
    } else {
      sql += ' AND category_id = ?';
      params.push(categoryId);
    }
  }
  return Number(queryOne(sql, params)?.used) || 0;
}
