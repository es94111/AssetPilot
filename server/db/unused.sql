-- 只給 sqlc 看，不會在任何資料庫執行。
--
-- v6 和 v7 都沒有用到這些欄位，從早期版本升級上來的資料庫也沒有（正式站就是這樣）。
-- 對 sqlc 隱藏以後，查詢一旦用到它們就無法產生程式，SELECT * 也不會包含。
ALTER TABLE public.budgets DROP COLUMN period, DROP COLUMN year, DROP COLUMN month;
ALTER TABLE public.recurring DROP COLUMN created_at;
ALTER TABLE public.stocks DROP COLUMN account_id, DROP COLUMN created_at;
