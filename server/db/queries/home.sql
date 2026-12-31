-- 新首頁，見 internal/dashboard/home.go。其餘的數字沿用儀表板、報表與帳戶的查詢。

-- name: HomeTotalBudget :many
-- 沒有綁定分類的就是總預算。升級上來的資料庫可能有兩筆（NULL 與空字串），採用最後修改的。
SELECT amount FROM budgets
 WHERE user_id = @user_id AND year_month = @year_month::text AND COALESCE(category_id, '') = ''
 ORDER BY COALESCE(updated_at, 0) DESC, id LIMIT 1;

-- name: HomeStarted :one
-- 這本帳有沒有記過帳或買賣過股票，不管多久以前。很久沒記的人才不會被當成新手。
SELECT (EXISTS (SELECT 1 FROM transactions WHERE transactions.user_id = @user_id)
     OR EXISTS (SELECT 1 FROM stock_transactions WHERE stock_transactions.user_id = @user_id))::boolean AS started;

-- name: HomeStart :one
-- 首頁的引導卡要看的事，見 internal/dashboard/start.go。帳號與設定跟著登入的人，其他屬於帳本。
-- 建立帳號的時間是文字，有的只有日期，所以只取前 10 個字。
SELECT LEFT(COALESCE(u.created_at, ''), 10)::text AS joined, COALESCE(s.dashboard_layout, '')::text AS layout,
       COALESCE(GREATEST((SELECT MAX(date) FROM transactions WHERE transactions.user_id = @user_id AND date <= @today::text),
                         (SELECT MAX(date) FROM stock_transactions WHERE stock_transactions.user_id = @user_id AND date <= @today::text)), '')::text AS last_date,
       (EXISTS (SELECT 1 FROM accounts WHERE accounts.user_id = @user_id AND COALESCE(initial_balance, 0) <> 0)
        OR (SELECT COUNT(*) FROM accounts WHERE accounts.user_id = @user_id) > 1)::boolean AS balance,
       EXISTS (SELECT 1 FROM recurring WHERE recurring.user_id = @user_id) AS recurring
  FROM users u LEFT JOIN user_settings s ON s.user_id = u.id WHERE u.id = @actor_id;

-- name: HomeSchedules :many
-- 啟用中的固定收支。停住的由 recurring.Stopped 判斷。
SELECT r.id, r.type, r.amount, r.currency, r.fx_fee, r.frequency, r.start_date, r.last_generated, r.note,
       (COALESCE(r.exclude_from_stats, 0) <> 0)::boolean AS excluded,
       c.name AS category_name, a.name AS account_name
  FROM recurring r
  LEFT JOIN categories c ON c.id = r.category_id AND c.user_id = r.user_id
  LEFT JOIN accounts a ON a.id = r.account_id AND a.user_id = r.user_id
 WHERE r.user_id = @user_id AND r.is_active = 1 AND r.type IN ('income', 'expense')
 ORDER BY r.id;

-- name: HomeStocks :many
SELECT id, symbol, name, market, current_price FROM stocks WHERE user_id = @user_id ORDER BY symbol, id;

-- name: HomeEntries :many
-- 條件和帳戶頁的 AccountsOwnerEntries 相同，也同樣不排序：餘額是浮點數相加，先後不同時剛好半分的餘額會差 1 分。
SELECT account_id::text AS account_id, date, type, amount, COALESCE(currency, '')::text AS currency,
       COALESCE(original_amount, 0)::numeric AS original_amount
  FROM transactions WHERE user_id = @user_id AND account_id IS NOT NULL;

-- name: HomeDailyExpense :many
-- 和儀表板、報表的支出相同。行事曆的 CalendarDailyTotals 會把 exclude_from_stats 是 NULL 的舊資料算進去，加起來對不上。
SELECT date, SUM(amount)::numeric AS total FROM transactions
 WHERE user_id = @user_id AND type = 'expense' AND exclude_from_stats = 0 AND date >= @from_date AND date <= @to_date
 GROUP BY date;
