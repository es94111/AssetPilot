-- v7.1 建議的預期效果。只在拋棄式副本執行，改寫期間不加索引、不改資料表。
-- 用法：docker exec -i ap49-pg psql -U postgres -d <bench_heavy 的副本> < v71-suggestions.sql
-- 每一項先列現況，再列建議的做法。每個查詢跑三次，看後兩次。
\timing on
\pset pager off
\o /dev/null
VACUUM ANALYZE transactions;
\set reader '''ledger-data:benchmark'''

\echo '== 1. 交易列表第 6000 頁：現況'
SELECT t.* FROM transactions t WHERE t.user_id=:reader ORDER BY t.date DESC, t.created_at DESC, t.id LIMIT 15 OFFSET 89985;
\g
\g
\echo '== 2. 關鍵字搜尋：現況'
SELECT count(*) FROM transactions t WHERE t.user_id=:reader AND lower(t.note) LIKE lower('%12345%');
\g
\g
\echo '== 3. 帳戶列表（10 萬筆）：現況讀回每一筆'
SELECT account_id::text, type, amount, COALESCE(currency,'')::text, COALESCE(original_amount,0)::numeric FROM transactions WHERE user_id='heavy' AND account_id IS NOT NULL;
\g
\g
\echo '== 3. 建議：由資料庫加總'
SELECT account_id, type, currency, sum(amount), sum(original_amount) FROM transactions WHERE user_id='heavy' AND account_id IS NOT NULL GROUP BY 1,2,3;
\g
\g
\echo '== 4. 發票配對觸發器，1,000 次：現況'
DO $$ DECLARE r record; BEGIN FOR r IN SELECT user_id,date,amount FROM transactions WHERE user_id='many' LIMIT 1000 LOOP PERFORM match_expense_invoices(r.user_id,r.date,r.amount); END LOOP; END $$;
\echo '== 4. 建議：在函式上設定 plan_cache_mode（新連線才會重新載入函式）'
ALTER FUNCTION match_expense_invoices(text,text,numeric) SET plan_cache_mode = force_generic_plan;
\c
\o /dev/null
\timing on
\set reader '''ledger-data:benchmark'''
DO $$ DECLARE r record; BEGIN FOR r IN SELECT user_id,date,amount FROM transactions WHERE user_id='many' LIMIT 1000 LOOP PERFORM match_expense_invoices(r.user_id,r.date,r.amount); END LOOP; END $$;

\echo '== 建立索引'
CREATE INDEX v71_page ON transactions (user_id, date DESC, created_at DESC, id);
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE INDEX v71_note ON transactions USING gin (lower(note) gin_trgm_ops);
VACUUM ANALYZE transactions;
\echo '== 1. 只加索引 v71_page，查詢不變'
SELECT t.* FROM transactions t WHERE t.user_id=:reader ORDER BY t.date DESC, t.created_at DESC, t.id LIMIT 15 OFFSET 89985;
\g
\g
\echo '== 1. 索引加上先找出那一頁的編號再讀整列'
SELECT t.* FROM (SELECT id FROM transactions WHERE user_id=:reader ORDER BY date DESC, created_at DESC, id LIMIT 15 OFFSET 89985) p JOIN transactions t ON t.id=p.id ORDER BY t.date DESC, t.created_at DESC, t.id;
\g
\g
\echo '== 2. 加上 v71_note，查詢不變'
SELECT count(*) FROM transactions t WHERE t.user_id=:reader AND lower(t.note) LIKE lower('%12345%');
\g
\g
\o
\echo '== 索引大小'
SELECT indexrelid::regclass, pg_size_pretty(pg_relation_size(indexrelid)) FROM pg_index WHERE indexrelid::regclass::text LIKE 'v71_%';
