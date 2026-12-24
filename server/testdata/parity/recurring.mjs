// Run via local.mjs only. Keep the clock override and the extra records outside
// the HTTP comparison stations and their common seed database.
import assert from 'node:assert/strict';
import { join } from 'node:path';
import { pacific } from '../check-user-time.mjs';

const { TEST_DATABASE_URL: url, HOME, ENV_PATH } = process.env;
if (!HOME || ENV_PATH !== join(HOME, '.env') || process.env.DATABASE_URL || process.env.DIRECT_URL ||
    !/^postgresql:\/\/postgres:[0-9a-f]{48}@127\.0\.0\.1:\d{1,5}\/parity_recurring_test$/.test(url ?? '')) {
  throw new Error('Run recurring checks with the disposable local parity database');
}
process.env.DATABASE_URL = url;

const { NextRequest } = await import('next/server');
const { initDB, getDB, queryOne, queryAll } = await import('../../../lib/db.ts');
const { initializeKeyring } = await import('../../../lib/keyring.ts');
const { createLoginSession } = await import('../../../lib/sessionHelpers.ts');
const { createAccount } = await import('../../../lib/accountWriteCore.ts');
const clock = await import('../../../lib/userTime.ts');
const toggle = await import('../../../app/api/recurring/[id]/toggle/route.ts');
const accounts = await import('../../../app/api/accounts/[id]/route.ts');
const recurring = await import('../../../app/api/recurring/process/route.ts');

await initDB();
const db = getDB();

function fixture(user, frequency, start) {
  db.run(`INSERT INTO users (id, email, password_hash, display_name, timezone, created_at)
          VALUES (?, ?, 'disabled', ?, ?, ?)`,
    [user, user + '@example.test', user, pacific, '2025-10-30T00:00:00Z']);
  db.run(`INSERT INTO recurring (id, user_id, type, amount, frequency, start_date)
          VALUES (?, ?, 'expense', 70, ?, ?)`, [user, user, frequency, start]);
  const { token } = createLoginSession(user, 0, {});
  async function invoke(handler, method, path, id) {
    const origin = 'http://localhost';
    const req = new NextRequest(origin + path, {
      method, headers: { Cookie: 'authToken=' + token, Origin: origin, 'Content-Type': 'application/json' },
      body: '{}',
    });
    const response = await handler(req, { params: Promise.resolve({ id }) });
    assert.equal(response.status, 200, method + ' ' + path);
    return response.json();
  }
  return {
    run: async () => (await invoke(recurring.POST, 'POST', '/api/recurring/process')).generated,
    toggle: async () => (await invoke(toggle.PATCH, 'PATCH', '/api/recurring/' + user + '/toggle', user)).isActive,
    remove: (id) => invoke(accounts.DELETE, 'DELETE', '/api/accounts/' + id, id),
    state: () => queryOne('SELECT last_generated, needs_attention FROM recurring WHERE user_id=? AND id=?', [user, user]),
    dates: () => queryAll(`SELECT source_recurring_id, date, scheduled_date, amount FROM transactions
                            WHERE user_id=? ORDER BY scheduled_date`, [user]).map((row) => {
      assert.equal(row.source_recurring_id, user);
      assert.equal(row.date, row.scheduled_date);
      assert.equal(row.amount, 70);
      return row.date;
    }),
  };
}

try {
  assert.equal(queryOne('SELECT current_database() AS db').db, 'parity_recurring_test');
  assert.equal(queryOne('SELECT count(*) AS n FROM recurring').n, 0);
  initializeKeyring();
  const midnight = Date.parse('2026-05-01T07:00:00Z');
  clock.__setNowMs(Date.parse('2025-10-30T12:00:00Z'));
  const monthly = fixture('rec02', 'monthly', '2025-10-30');
  const paused = fixture('rec02-paused', 'monthly', '2025-10-30');
  assert.equal(await monthly.run(), 1);
  assert.equal(await paused.run(), 1);
  assert.equal(await paused.toggle(), false);
  clock.__setNowMs(midnight - 1);
  assert.equal(await paused.run(), 0);
  // 使用者自己暫停的期間不補記，伺服器停機的期間要補記。
  assert.equal(await paused.toggle(), true);
  assert.equal(await paused.run(), 1);
  assert.deepEqual(paused.dates(), ['2025-10-30', '2026-04-30']);
  assert.equal(await monthly.run(), 6);
  assert.equal(await monthly.run(), 0);
  assert.deepEqual(monthly.dates(), [
    '2025-10-30', '2025-11-30', '2025-12-30', '2026-01-30', '2026-02-28', '2026-03-30', '2026-04-30',
  ]);
  assert.equal(monthly.state().last_generated, '2026-04-30');
  console.log('REC-02 verified initial entry, six catch-up dates, replay and no catch-up after a pause');

  const orphan = fixture('rec03', 'monthly', '2026-05-01');
  function bank(name) {
    const result = createAccount('rec03', { name, category: 'bank', currency: 'TWD', initialBalance: 0 });
    assert.ok(result.ok);
    return result.account.id;
  }
  const keep = bank('keep');
  const target = bank('monthly');
  db.run("UPDATE recurring SET account_id=? WHERE id='rec03'", [target]);
  assert.deepEqual(await orphan.remove(target), { ok: true });
  assert.deepEqual(queryAll("SELECT id FROM accounts WHERE user_id='rec03'"), [{ id: keep }]);
  assert.equal(orphan.state().needs_attention, 0);

  const daily = fixture('rec04', 'daily', '2026-05-01');
  assert.equal(clock.todayInUserTz(pacific), '2026-04-30');
  assert.equal(await daily.run(), 0);
  assert.deepEqual(daily.dates(), []);
  assert.equal(daily.state().last_generated, null);
  clock.__setNowMs(midnight);
  assert.equal(clock.todayInUserTz(pacific), '2026-05-01');
  assert.equal(await orphan.run(), 0);
  assert.equal(await orphan.run(), 0);
  assert.deepEqual(orphan.dates(), []);
  assert.deepEqual(orphan.state(), { needs_attention: 1, last_generated: null });
  console.log('REC-03 verified deleted account, attention flag and zero transactions');

  assert.equal(await daily.run(), 1);
  assert.equal(await daily.run(), 0);
  assert.deepEqual(daily.dates(), ['2026-05-01']);
  assert.equal(daily.state().last_generated, '2026-05-01');
  console.log('REC-04 verified Pacific midnight, generated 0 then 1 then 0');
} finally {
  clock.__setNowMs(null);
  db.close();
}
