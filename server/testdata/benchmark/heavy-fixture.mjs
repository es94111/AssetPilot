// 重操作用的資料，加在 fixture.mjs 的 10 萬筆之後，另存成一份範本，不影響三條路由的基準。
// 由 prepare() 以子程序執行。只接受量測用的拋棄式資料庫。
import assert from 'node:assert/strict';
import { writeFileSync } from 'node:fs';
import { join } from 'node:path';
import pg from 'pg';

assert.match(process.env.DATABASE_URL, /^postgresql:\/\/postgres:[0-9a-f]{48}@127\.0\.0\.1:\d+\/bench_heavy$/);
const client = new pg.Client({ connectionString: process.env.DATABASE_URL });
await client.connect();
// heavy：個人帳本有 10 萬筆。importer：匯入 1 萬筆。investor：40 檔美股、5,000 筆交易。
// many：100 個帳戶、1 萬筆交易、30 個儲蓄目標。jobs：長測時觸發各種自動工作。
await client.query(`
  BEGIN;
  SET LOCAL session_replication_role = replica; -- 沒有發票，不必逐筆比對，10 萬筆可省下一分多鐘
  UPDATE users SET is_admin=1, admin_role='super' WHERE id='reader-1';
  INSERT INTO users (id,email,password_hash,display_name,created_at)
    SELECT u, u||'@example.test','disabled',u,'2026-01-01' FROM unnest(ARRAY['heavy','importer','investor','many','jobs']) u;
  INSERT INTO categories (id,user_id,name,type,parent_id)
    SELECT u||'-cat-'||n, u, '分類 '||n,'expense',CASE WHEN n=0 THEN '' ELSE u||'-cat-0' END
    FROM unnest(ARRAY['heavy','importer','many','jobs']) u, generate_series(0,10) n;
  INSERT INTO accounts (id,user_id,name,created_at)
    SELECT u||'-acc-'||n, u, '帳戶 '||n, '2026-01-01' FROM unnest(ARRAY['heavy','importer','jobs']) u, generate_series(1,5) n;
  INSERT INTO accounts (id,user_id,name,created_at)
    SELECT 'many-acc-'||n, 'many', '帳戶 '||n, '2026-01-01' FROM generate_series(1,100) n;
  INSERT INTO transactions (id,user_id,type,amount,currency,original_amount,twd_amount,date,category_id,account_id,note,created_at,updated_at)
    SELECT 'heavy-'||n,'heavy','expense',1+n%997,'TWD',1+n%997,1+n%997,(date '2026-01-01'+n%357)::text,
      'heavy-cat-'||(1+n%10),'heavy-acc-'||(1+n%5),'個人 '||n,1767225600000::bigint+n,1767225600000::bigint+n FROM generate_series(1,100000) n;
  INSERT INTO transactions (id,user_id,type,amount,currency,original_amount,twd_amount,date,category_id,account_id,note,created_at,updated_at)
    SELECT 'many-'||n,'many',CASE WHEN n%4=0 THEN 'income' ELSE 'expense' END,1+n%997,'TWD',1+n%997,1+n%997,(date '2026-01-01'+n%357)::text,
      'many-cat-'||(1+n%10),'many-acc-'||(1+n%100),'多帳戶 '||n,1767225600000::bigint+n,1767225600000::bigint+n FROM generate_series(1,10000) n;
  INSERT INTO savings_goals (id,user_id,name,target_amount,target_date,start_date,account_id,created_at,updated_at)
    SELECT 'goal-'||n,'many','目標 '||n,100000,'2027-12-31','2026-01-01','many-acc-'||n,n,n FROM generate_series(1,30) n;
  INSERT INTO stocks (id,user_id,symbol,market,name,shares,avg_cost,currency,created_at,updated_at,current_price)
    SELECT 'stock-'||n,'investor','BN'||chr(65+n/26)||chr(65+n%26),'US','測試 '||n,1000,100,'USD',n,n,100 FROM generate_series(1,40) n;
  INSERT INTO stock_transactions (id,user_id,stock_id,type,shares,price,fee,tax,date,created_at)
    SELECT 'trade-'||n,'investor','stock-'||(1+n%40),CASE WHEN n%200>=160 THEN 'sell' ELSE 'buy' END,CASE WHEN n%200>=160 THEN 5 ELSE 10 END,
      90+n%30,1,0,(date '2023-06-01'+n/4)::text,n FROM generate_series(1,5000) n;
  INSERT INTO stock_dividends (id,user_id,stock_id,amount,shares,date,cash_dividend,created_at)
    SELECT 'div-'||n,'investor','stock-'||(1+n%40),20,100,(date '2023-07-01'+n*2)::text,20,n FROM generate_series(1,600) n;
  INSERT INTO stocks (id,user_id,symbol,market,name,shares,avg_cost,currency,created_at,updated_at,current_price)
    SELECT 'jobs-stock-'||n,'jobs',(2300+n)::text,'TW','台股 '||n,1000,100,'TWD',n,n,100 FROM generate_series(1,20) n;
  INSERT INTO stock_transactions (id,user_id,stock_id,type,shares,price,date,created_at)
    SELECT 'jobs-trade-'||n,'jobs','jobs-stock-'||n,'buy',1000,100,'2026-01-05',n FROM generate_series(1,20) n;
  COMMIT;`);
await client.query('VACUUM ANALYZE');
await client.end();

const { initDB, getDB } = await import('../../../lib/db.ts');
await initDB();
const { initializeKeyring } = await import('../../../lib/keyring.ts');
const { createLoginSession } = await import('../../../lib/sessionHelpers.ts');
initializeKeyring();
const tokens = Object.fromEntries(['heavy', 'importer', 'investor', 'many', 'jobs'].map((id) => [id, createLoginSession(id, 0, {}).token]));
await getDB().close();
writeFileSync(join(process.env.HOME, 'heavy.json'), JSON.stringify(tokens));
process.exit();
