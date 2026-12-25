-- 同一天的交易沒有指定先後，與 Node 相同，由 PostgreSQL 決定。條件和 Node 逐字相同，
-- 才會用同一個索引讀取，金額相同的分類也才會有一樣的先後。
-- name: ReportsTransactions :many
SELECT t.id, t.amount::text AS amount, t.date, t.category_id, t.type,
       c.name AS cat_name, c.color AS cat_color, c.parent_id AS cat_parent_id,
       p.name AS cat_parent_name, p.color AS cat_parent_color
  FROM transactions t
  LEFT JOIN categories c ON t.category_id = c.id AND c.user_id = t.user_id
  LEFT JOIN categories p ON c.parent_id = p.id AND p.user_id = t.user_id
 WHERE t.user_id = @user_id AND t.date >= @from_date AND t.date <= @to_date AND t.exclude_from_stats = 0 AND t.type = @type
 ORDER BY t.date;

-- name: ReportsIncomeExpense :many
SELECT t.id, t.amount::text AS amount, t.date, t.category_id, t.type,
       c.name AS cat_name, c.color AS cat_color, c.parent_id AS cat_parent_id,
       p.name AS cat_parent_name, p.color AS cat_parent_color
  FROM transactions t
  LEFT JOIN categories c ON t.category_id = c.id AND c.user_id = t.user_id
  LEFT JOIN categories p ON c.parent_id = p.id AND p.user_id = t.user_id
 WHERE t.user_id = @user_id AND t.date >= @from_date AND t.date <= @to_date AND t.exclude_from_stats = 0 AND t.type IN ('income', 'expense')
 ORDER BY t.date;

-- name: ReportsAnyEntry :one
-- 這段期間有沒有記過帳，不分類型，也包含不列入統計的。
SELECT EXISTS (SELECT FROM transactions WHERE user_id = @user_id AND date >= @from_date AND date <= @to_date);

-- name: ReportsExpenseCategories :many
SELECT c.id, c.name AS cat_name, c.color AS cat_color, c.parent_id AS cat_parent_id,
       p.name AS cat_parent_name, p.color AS cat_parent_color
  FROM categories c LEFT JOIN categories p ON p.id = c.parent_id AND p.user_id = c.user_id
 WHERE c.user_id = @user_id AND c.type = 'expense';

-- name: ReportsTimezone :one
SELECT timezone FROM users WHERE id = @id;
