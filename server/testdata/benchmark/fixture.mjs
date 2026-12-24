// Only called by the benchmark child with an empty, disposable PostgreSQL 17 database.
// Fixed primary keys, amounts and dates make later runs on Go reproducible.
import assert from 'node:assert/strict';
import { join } from 'node:path';

export function checkFixture(env) {
  if (!env.HOME || env.ENV_PATH !== join(env.HOME, '.env') || !/^bench-[a-zA-Z0-9]{6}$/.test(env.HOME.split('/').at(-1)) ||
      !/^postgresql:\/\/postgres:[0-9a-f]{48}@127\.0\.0\.1:[1-9][0-9]{3,4}\/assetpilot_bench_test$/.test(env.DATABASE_URL) ||
      env.DIRECT_URL) throw new Error('Use the disposable loopback benchmark launcher');
}

export async function setup() {
  checkFixture(process.env);
  const { default: pg } = await import('pg'); // 只檢查環境的子程序不需要套件
  const client = new pg.Client({ connectionString: process.env.DATABASE_URL });
  await client.connect();
  try {
    const { rows } = await client.query("SELECT count(*)::int AS n FROM pg_tables WHERE schemaname='public'");
    assert.equal(rows[0].n, 0, 'Expected an empty benchmark database');
    const { initDB, getDB } = await import('../../../lib/db.ts');
    await initDB();
    const db = getDB();
    try {
      const { initializeKeyring } = await import('../../../lib/keyring.ts');
      const { createLoginSession } = await import('../../../lib/sessionHelpers.ts');
      initializeKeyring();
      await client.query(`
        BEGIN;
        INSERT INTO users (id,email,password_hash,display_name,created_at)
          SELECT 'reader-'||n,'reader-'||n||'@example.test','disabled','Reader '||n,'2026-01-01'
          FROM generate_series(1,20) n;
        INSERT INTO financial_ledgers (id,name,owner_user_id,data_owner_id,is_shared,created_at,updated_at)
          VALUES ('benchmark','測試帳本','reader-1','ledger-data:benchmark',1,1,1);
        INSERT INTO ledger_members (ledger_id,user_id,role,joined_at)
          SELECT 'benchmark','reader-'||n,CASE WHEN n=1 THEN 'owner' ELSE 'viewer' END,1
          FROM generate_series(1,20) n;
        INSERT INTO accounts (id,user_id,name,created_at)
          VALUES ('bench-bank','ledger-data:benchmark','測試帳戶','2026-01-01');
        INSERT INTO categories (id,user_id,name,type,parent_id)
          SELECT 'cat-'||n,'ledger-data:benchmark','分類 '||n,'expense',CASE WHEN n=0 THEN '' ELSE 'cat-0' END
          FROM generate_series(0,10) n;
        INSERT INTO transactions
          (id,user_id,type,amount,currency,original_amount,twd_amount,date,category_id,account_id,note,created_at,updated_at)
          SELECT 'tx-'||n,'ledger-data:benchmark','expense',1+n%997,'TWD',1+n%997,1+n%997,
            (date '2026-01-01'+n%365)::text,'cat-'||(1+n%10),'bench-bank','測試 '||n,
            1767225600000::bigint+n,1767225600000::bigint+n FROM generate_series(1,100000) n;
        COMMIT;
        ANALYZE transactions;`);
      const result = await client.query(`SELECT count(*)::int AS total,
        sum(amount) FILTER (WHERE date LIKE '2026-11-%')::bigint AS november,
        encode(sha256(convert_to(string_agg(row_to_json(t)::text, E'\\n' ORDER BY id),'UTF8')),'hex') AS fixture
        FROM transactions t`);
      const { total, november, fixture } = result.rows[0];
      assert.equal(total, 100000);
      assert.ok(Number(november) > 0);
      const users = Array.from({ length: 20 }, (_, i) => createLoginSession('reader-' + (i + 1), 0, {}).token);
      assert.equal(new Set(users).size, 20);
      return { users, fixture, total, november: Number(november) };
    } finally {
      await db.close();
    }
  } finally {
    await client.end();
  }
}
