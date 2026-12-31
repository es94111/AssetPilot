// Internal child of local.mjs. Create both databases from one disconnected seed.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { createHash, randomBytes, randomInt } from 'node:crypto';
import { createProviders } from './providers.mjs';
import { seedGrants, verifyRecovery } from './recovery.mjs';
import { device, seedRecognition, recognitionEnv } from './recognition.mjs';
import { storageEnv } from './storage.mjs';
import { otherEndpoint } from './push.mjs';
import { localMail } from './mail.mjs';
import { once } from 'node:events';
import { createServer } from 'node:net';
import { createInterface } from 'node:readline';
import { join } from 'node:path';
import { readdirSync, readFileSync } from 'node:fs';
import { setTimeout as delay } from 'node:timers/promises';
import pg from 'pg';
import { bindIDs, differences, snapshot } from './database.mjs';
import { installImportFault, verifyTransactionImports } from './transaction-imports.mjs';
import { verifyCSVImports } from './csv-imports.mjs';
import { verifyOFXImports } from './ofx-imports.mjs';
import { verifyPerformanceAudits } from './investments.mjs';
import { verifyInvoiceBindings } from './invoices.mjs';
import { bindReceipts } from './receipts.mjs';
import { goStation } from './go-station.mjs';
import { repository, referenceDir } from '../reference.mjs';
import { text } from 'node:stream/consumers';
import { matches, operations } from './coverage.mjs';
import { requestsFor, runsFor } from './scenarios.mjs';

const scenarios = runsFor(process.env.PARITY_SUITE)[Number(process.env.PARITY_RUN)];
const setupToken = process.env.PARITY_SUITE === 'setup' ? randomBytes(32).toString('hex') : '';
const empty = setupToken && process.env.PARITY_RUN === '0';
if (!scenarios?.length) throw new Error('Select a non-empty parity suite');

const { PARITY_PG_PORT: port, PARITY_PG_PASSWORD: password, HOME: home } = process.env;
if (!/^\d+$/.test(port) || !/^[0-9a-f]{48}$/.test(password) || process.env.DATABASE_URL ||
    process.env.ENV_PATH !== join(home, '.env')) throw new Error('Use local.mjs in an isolated checkout.');
const url = `postgresql://postgres:${password}@127.0.0.1:${port}/`;
const admin = new pg.Client({ connectionString: url + 'postgres' });
const children = [];
const issued = [];
let duplicateNotNullBytes = 0;
const mail = [];
// --go 模式才有值：右站改成 Go 在前、Next.js 在後，左站仍是 Node。
const go = process.env.PARITY_GO ? goStation(process.env.PARITY_GO, home, process.env.PARITY_SUITE) : null;
const adminClock = Math.ceil(Date.now() / 1000) * 1000 + 10000;

async function seed() {
  await admin.query('CREATE DATABASE parity_seed_test');
  // TEST_SCHEMA=legacy：先放入從早期版本升級上來的結構，兩站都在這種資料庫上比對。
  if (process.env.TEST_SCHEMA === 'legacy') {
    const old = new pg.Client({ connectionString: url + 'parity_seed_test' });
    await old.connect();
    await old.query(readFileSync(new URL('../../internal/testdb/legacy.sql', import.meta.url), 'utf8'));
    // 這四欄 Node 沒有寫入，舊結構會留下 NULL。Go 明確寫入空字串，和全新的結構相同，兩個版本讀取時也都當成一樣。
    // 只改預設值，其他欄位仍然要求完全相同。
    await old.query(`ALTER TABLE public.transactions ALTER COLUMN scheduled_date SET DEFAULT '', ALTER COLUMN source_recurring_id SET DEFAULT '';
      ALTER TABLE public.stock_transactions ALTER COLUMN recurring_plan_id SET DEFAULT '', ALTER COLUMN period_start_date SET DEFAULT ''`);
    await old.end();
  }
  process.env.DATABASE_URL = url + 'parity_seed_test';
  const { initDB, getDB } = await import('../../../lib/db.ts');
  await initDB();
  const grants = new pg.Client({ connectionString: url + 'parity_seed_test' });
  await grants.connect();
  try {
    // 之後的升級，和 db/embed.go 的 Upgrades 相同。
    for (const name of ['grants', 'push_devices', 'apple_grants', 'ledger_invites']) await grants.query(readFileSync(new URL(`../../db/${name}.sql`, import.meta.url), 'utf8'));
    if (process.env.PARITY_SUITE === 'storage' && go?.groups.split(',').some((group) => group === 'all' || group === 'admin')) {
      // 複製 Node postgresBackup.ts 的 SQL 排版，依實際資料表計算重複的 NOT NULL 位元組數。
      const { rows } = await grants.query(`SELECT COALESCE(SUM(octet_length(
        'ALTER TABLE "' || replace(t.relname, '"', '""') || '" ADD CONSTRAINT "' ||
        replace(c.conname, '"', '""') || '" ' || pg_get_constraintdef(c.oid) || ';' || chr(10))), 0)::int AS bytes
        FROM pg_constraint c JOIN pg_class t ON t.oid=c.conrelid
        WHERE c.contype='n' AND t.relnamespace='public'::regnamespace
        AND t.relname NOT LIKE 'pg_%' AND t.relname NOT LIKE 'assetpilot_migration_%'`);
      duplicateNotNullBytes = rows[0].bytes;
      console.log('Node 備份重複的 NOT NULL 大小', duplicateNotNullBytes);
    }
  }
  finally { await grants.end(); }
  const db = getDB();
  try {
    const { initializeKeyring } = await import('../../../lib/keyring.ts');
    const { createLoginSession } = await import('../../../lib/sessionHelpers.ts');
    const { createSharedLedger } = await import('../../../lib/ledgerCore.ts');
    const { createAccount } = await import('../../../lib/accountWriteCore.ts');
    initializeKeyring();
    const inputs = {};
    if (setupToken) inputs.setupToken = setupToken;
    if (empty) return inputs;
    if (process.env.PARITY_SUITE === 'storage') inputs.backupPhrase = randomBytes(32).toString('hex');
    const phone = process.env.PARITY_SUITE === 'recognition';
    if (phone) await seedRecognition(inputs);
    const roles = ['owner', 'viewer', 'admin', 'guest'];
    if (process.env.PARITY_SUITE === 'identity') roles.push('disposable');
    for (const role of roles) {
      db.run('INSERT INTO users (id,email,password_hash,display_name,is_admin,admin_role,created_at) VALUES (?,?,?,?,?,?,?)',
        [role, role + '@example.test', 'disabled', role, role === 'admin' ? 1 : 0,
          role === 'admin' ? 'super' : '', new Date().toISOString()]);
      inputs[role + 'Token'] = createLoginSession(role, 0, phone ? { 'x-assetpilot-device-id': device } : {}).token;
    }
    if (['passkeys', 'admin', 'storage'].includes(process.env.PARITY_SUITE)) {
      const role = process.env.PARITY_SUITE === 'passkeys' ? 'owner' : 'admin';
      if (role === 'admin') {
        db.run("INSERT INTO passkey_credentials (credential_id,user_id,public_key,algorithm,created_at) VALUES ('stale-admin','admin','unused','ES256','2026-01-01')");
      }
      const stale = createLoginSession(role, 0, {});
      db.run('UPDATE login_sessions SET login_at = login_at - 600000 WHERE id = ?', [stale.sessionId]);
      inputs.staleToken = stale.token;
    }
    if (process.env.PARITY_SUITE === 'identity') {
      db.run(`INSERT INTO web_push_subscriptions (id,user_id,endpoint,p256dh,auth,user_agent,created_at,updated_at,last_success_at,failure_count,disabled_at)
              VALUES ('other-device','guest',?,'unused','unused','local',1,1,0,0,0)`, [otherEndpoint]);
      db.run("UPDATE users SET google_id = 'local-' || id WHERE id IN ('owner','guest')");
      db.run("UPDATE users SET apple_id = 'local-apple' WHERE id = 'owner'");
      for (const [id, role] of [[1, 'owner'], [2, 'owner'], [3, 'owner'], [4, 'guest']]) {
        db.run(`INSERT INTO passkey_credentials (credential_id,user_id,public_key,algorithm,created_at)
                VALUES (?,?,'unused','ES256',?)`, ['local-key-' + id, role, new Date().toISOString()]);
      }
    }
    const { getOrCreateUserCurrencySettings } = await import('../../../lib/userCurrencySettings.ts');
    getOrCreateUserCurrencySettings('owner');
    getOrCreateUserCurrencySettings('viewer');
    inputs.extraSession = createLoginSession('owner', 0, { 'user-agent': 'Tablet Fixture' }).sessionId;
    const ledger = createSharedLedger('owner', '測試共用帳本');
    inputs.ledger = ledger.id;
    db.run("INSERT INTO ledger_members (ledger_id,user_id,role,joined_at) VALUES (?,?,'viewer',?)",
      [inputs.ledger, 'viewer', Date.now()]);
    const { ensurePersonalLedger, writeLedgerAudit } = await import('../../../lib/ledgerContext.ts');
    ensurePersonalLedger('owner');
    writeLedgerAudit({ ledgerId: ledger.id, actorUserId: 'owner', actorRole: 'owner',
      action: 'ledger.created', resourceType: 'ledgers', resourceId: ledger.id, result: 'success' });
    inputs.handoff = createSharedLedger('owner', '移交測試').id;
    for (const [id, role] of [['admin', 'editor'], ['viewer', 'viewer']]) {
      db.run('INSERT INTO ledger_members (ledger_id,user_id,role,joined_at) VALUES (?,?,?,?)',
        [inputs.handoff, id, role, Date.now()]);
    }
    inputs.invitationToken = randomBytes(32).toString('hex');
    const hash = createHash('sha256').update(inputs.invitationToken).digest('hex');
    const now = Date.now();
    db.run(`INSERT INTO ledger_invitations (id,ledger_id,email,role,token_hash,invited_by,created_at,expires_at)
            VALUES ('initial',?,'guest@example.test','viewer',?,'owner',?,?)`, [ledger.id, hash, now, now + 3600000]);
    for (const [key, owner] of [['bank', ledger.dataOwnerId], ['personalFrom', 'owner'], ['personalTo', 'owner']]) {
      const result = createAccount(owner, { name: key, category: 'bank', currency: 'TWD', initialBalance: 5000 });
      assert.ok(result.ok);
      inputs[key] = result.account.id;
    }
    if (process.env.PARITY_SUITE === 'core') {
      for (const [key, owner] of [['ledgerUsd', ledger.dataOwnerId], ['personalUsd', 'owner']]) {
        const result = createAccount(owner, { name: key, category: 'bank', currency: 'USD', initialBalance: 0 });
        assert.ok(result.ok);
        inputs[key] = result.account.id;
      }
    }
    const { insertIncomeExpenseTransaction } = await import('../../../lib/transactionWriteCore.ts');
    for (const key of ['noteTx', 'aiTx', 'batchTx']) {
      const tx = insertIncomeExpenseTransaction({
        userId: ledger.dataOwnerId, type: 'expense', accountId: inputs.bank, date: '2026-11-15',
        twdAmount: 100, currency: 'TWD', originalAmount: 100, fxRate: 1, fxFee: 0, note: key,
        aiCreated: key === 'aiTx',
      });
      inputs[key] = tx.id;
    }
    db.run("UPDATE transactions SET note_ai_modified=1,pre_ai_note='原備註',updated_at=1795000000000 WHERE id=?",
      [inputs.noteTx]);
    const card = createAccount(ledger.dataOwnerId, {
      linkedBankId: inputs.bank,
      overseasFeeRate: process.env.PARITY_SUITE === 'core' ? 1.5 : null,
      name: '信用卡測試', category: 'credit_card', currency: 'TWD', statementClosingDay: 25, initialBalance: -500,
    });
    assert.ok(card.ok);
    inputs.card = card.account.id;
    if (process.env.PARITY_SUITE === 'api') {
      const { createApiToken } = await import('../../../lib/apiTokenAuth.ts');
      const { API_TOKEN_SCOPES } = await import('../../../lib/apiTokenCore.ts');
      const { createCategory } = await import('../../../lib/categoryWriteCore.ts');
      // Give both tokens the same scopes. Only ledger membership should prevent the viewer writing.
      for (const role of ['owner', 'viewer']) {
        inputs[role + 'ApiToken'] = createApiToken(role, 'parity-' + role, API_TOKEN_SCOPES).token;
      }
      const parent = createCategory(ledger.dataOwnerId, { name: '測試交通', type: 'expense', color: '#112233' });
      assert.ok(parent.ok);
      inputs.parent = parent.category.id;
      // Candidates sort by creation time, then random ID. Give the two partial payments distinct times.
      for (const [key, amount, created] of [['invoiceTx', 100, now], ['invoiceOther', 20, now - 1000]]) {
        inputs[key] = insertIncomeExpenseTransaction({
          userId: 'owner', type: 'expense', accountId: inputs.personalFrom, date: '2026-11-05',
          twdAmount: amount, currency: 'TWD', originalAmount: amount, fxRate: 1, fxFee: 0, note: '發票候選支出',
        }).id;
        db.run('UPDATE transactions SET created_at=? WHERE id=?', [created, inputs[key]]);
      }
    }
    if (process.env.PARITY_SUITE === 'admin') {
      db.run(`INSERT INTO users (id,email,password_hash,display_name,created_at)
              VALUES ('discard','discard@example.test','disabled','合成測試',?)`, [new Date().toISOString()]);
      for (const id of ['single', 'one', 'two']) {
        db.run(`INSERT INTO login_attempt_logs (id,user_id,email,login_at,ip_address,login_method,is_admin_login,is_success,failure_reason,country,user_agent,device_id)
                VALUES (?,'owner','owner@example.test',?,'127.0.0.1','passkey',0,1,'','TW','Test','')`, [id, now]);
      }
      db.run(`INSERT INTO data_operation_audit_log (id,user_id,role,action,ip_address,user_agent,timestamp,result,is_admin_operation,metadata)
              VALUES ('old-log','owner','user','test.old','127.0.0.1','Test','2001-01-01T00:00:00.000Z','success',0,'{}')`);
    }
    if (process.env.PARITY_SUITE === 'core') installImportFault(db);
    if (process.env.PARITY_SUITE === 'recovery') seedGrants(db);
    if (process.env.PARITY_SUITE === 'investments') {
      db.run("UPDATE system_settings SET stock_auto_update_enabled=0 WHERE id=1");
      db.run(`INSERT INTO categories (id,user_id,name,type,color,sort_order)
              VALUES ('export-category',?,'匯出,測試','expense','#778899',-100)`, [ledger.dataOwnerId]);
      db.run(`INSERT INTO stocks (id,user_id,symbol,market,name,currency,updated_at)
              VALUES ('batch-stock',?,'2881','TW','批次測試','TWD',?)`, [ledger.dataOwnerId, now]);
      db.run(`INSERT INTO stock_transactions (id,user_id,stock_id,type,shares,price,fee,tax,date,note,created_at)
              VALUES ('batch-buy',?,'batch-stock','buy',10,40,1,0,'2026-01-10','批次買進',?)`, [ledger.dataOwnerId, now]);
      db.run(`INSERT INTO stock_dividends (id,user_id,stock_id,date,cash_dividend,stock_dividend_shares,account_id,note,created_at)
              VALUES ('batch-dividend',?,'batch-stock','2026-02-10',25,0,?,'批次配息',?)`, [ledger.dataOwnerId, inputs.bank, now]);
    }
    return inputs;
  } finally {
    db.close();
  }
}

// 不用系統配發的連接埠：那個範圍也給所有對外連線使用，伺服器還沒啟動完就可能被別人占走。
async function freePort() {
  for (;;) {
    const candidate = randomInt(20000, 32000);
    const listener = createServer();
    listener.listen(candidate, '127.0.0.1');
    try {
      await once(listener, 'listening');
    } catch (error) {
      if (error.code !== 'EADDRINUSE') throw error;
      continue;
    }
    await new Promise((resolve) => listener.close(resolve));
    return candidate;
  }
}

async function start(database, providerEnv) {
  const assigned = await freePort();
  // 比對器連到 assigned。有 Go 站時由它接收，Next.js 改用另一個連接埠。
  const behindGo = go && database === 'parity_b_test';
  const nextPort = behindGo ? await freePort() : assigned;
  const smtp = await localMail(join(home, database, 'smtp'));
  mail.push(smtp);
  const env = {
    ...(process.env.PARITY_SUITE === 'admin' ? {
      PHOTO_MASTER_KEY: randomBytes(32).toString('base64'), PARITY_NOW: String(adminClock),
      SSL_PATH: join(home, database, 'certificates'),
    } : {}),
    ...(process.env.PARITY_SUITE === 'recognition' ? {
      ...recognitionEnv, NOTIFICATION_AI_SETTINGS_KEY: process.env.NOTIFICATION_AI_SETTINGS_KEY,
    } : {}),
    ...(process.env.PARITY_SUITE === 'storage' ? storageEnv() : {}),
    ...providerEnv,
    ...(setupToken ? { SETUP_BOOTSTRAP_TOKEN: setupToken } : {}),
    ...(process.env.PARITY_SUITE === 'admin' ? {} : { PARITY_ISSUANCE_NOW: String(adminClock) }),
    ...(['passkeys', 'recovery', 'setup', 'providers'].includes(process.env.PARITY_SUITE) ? { ALLOWED_ORIGINS: `https://example.test,http://127.0.0.1:${assigned}` } : {}),
    ...(process.env.PARITY_SUITE === 'identity' ? { PARITY_PUSH: '1', ALLOWED_ORIGINS: `https://example.test,http://127.0.0.1:${assigned}` } : {}),
    PARITY_MARKET: process.env.PARITY_SUITE === 'investments' ? '1' : '0',
    PARITY_LOG: database, INVOS_CONNECTION_ENCRYPTION_KEY: randomBytes(32).toString('base64'),
    TRANSACTION_PHOTO_LOCAL_DIR: join(home, database, 'photos'),
    ...smtp.env, PATH: process.env.PARITY_SUITE === 'storage' ? home : process.env.PATH, HOME: home, PORT: String(nextPort), ENV_PATH: process.env.ENV_PATH,
    NEXT_TELEMETRY_DISABLED: '1', DATABASE_URL: url + database, ASSETPILOT_GO_JOBS: process.env.ASSETPILOT_GO_JOBS,
    ...(behindGo ? go.bridgeEnv : {}),
  };
  const child = spawn(process.execPath, [
    '--import', new URL('../reference-hooks.mjs', import.meta.url).href, '--import', new URL('./offline.mjs', import.meta.url).href, 'node_modules/next/dist/bin/next', 'start', '--hostname', '127.0.0.1', '--port', String(nextPort),
  ], { stdio: ['ignore', 'ignore', 'ignore', go ? go.ids(database) : 'pipe'], env });
  if (!go) {
    const ids = [];
    issued.push(ids);
    const lines = createInterface({ input: child.stdio[3] });
    lines.on('line', (id) => ids.push(id));
  }
  children.push(child);
  await ready(child, nextPort, database);
  if (behindGo) {
    const front = go.launch({ ...env, ASSETPILOT_GO_JOBS: 'invoice-match' }, assigned, nextPort);
    children.push(front);
    await ready(front, assigned, 'Go');
    await go.selfCheck(assigned, adminClock);
  }
  return assigned;
}

async function ready(child, assigned, name) {
  for (let i = 0; i < 100 && child.exitCode === null; i++) {
    await delay(200);
    try {
      const health = await fetch(`http://127.0.0.1:${assigned}/api/health`, { signal: AbortSignal.timeout(500), redirect: 'error' });
      if ((await health.json()).status === 'ok' && child.exitCode === null) return;
    } catch { /* The server is still starting. */ }
  }
  throw new Error('Local instance failed to start for ' + name);
}

async function checkViewer(database, inputs) {
  const db = new pg.Client({ connectionString: url + database });
  await db.connect();
  try {
    const { rows } = await db.query(
      // 只核對網頁的請求。API Token 與 AI 工具的紀錄由整個資料庫的比對核對。
      "SELECT action FROM ledger_audit_log WHERE actor_user_id='viewer' AND result='denied_read_only' AND action !~ '/api/v1/|^MCP '");
    const { isLedgerDataPath } = await import('../../../lib/ledgerPolicy.ts');
    const expected = scenarios.filter((c) => c.kind === 'viewer' && isLedgerDataPath(c.path.split('?')[0]));
    assert.equal(rows.length, expected.length, 'read-only member audit count');
    const actions = rows.map(({ action }) => action);
    for (const c of expected) {
      const op = operations.find((entry) => entry.operationId === c.operation);
      const index = actions.findIndex((action) => {
        const [method, path] = action.split(' ');
        return method === op.method && matches(op.path, path);
      });
      assert.notEqual(index, -1, 'missing read-only audit for ' + c.operation);
      actions.splice(index, 1);
    }
    if (process.env.PARITY_SUITE === 'identity') {
      const users = await db.query("SELECT id FROM users WHERE id IN ('guest','disposable','owner','viewer','admin') ORDER BY id");
      assert.deepEqual(users.rows.map((r) => r.id), ['admin', 'owner', 'viewer']);
      const remaining = await db.query("SELECT credential_id FROM passkey_credentials WHERE user_id = 'owner'");
      assert.deepEqual(remaining.rows, [{ credential_id: 'local-key-3' }]);
      const loggedOut = await db.query("SELECT user_id FROM login_sessions WHERE revoked_at > 0 ORDER BY user_id");
      assert.deepEqual(loggedOut.rows.map((r) => r.user_id), ['owner', 'viewer']);
      console.log(database, 'account removal and retained login method verified');
    }
    if (process.env.PARITY_SUITE === 'api') {
      await verifyInvoiceBindings(db, inputs);
      console.log(database, 'INV-01/02 verified released invoice, deleted expense and retained income');
    }
    if (process.env.PARITY_SUITE === 'core') {
      const leftover = await db.query(
        "SELECT count(*)::int AS n FROM transactions WHERE account_id=$1 AND (is_fx_fee=1 OR note='TXN-01')",
        [inputs.card]);
      assert.equal(leftover.rows[0].n, 0, 'TXN-01 left a main or fee row on the test card');
      console.log(database, 'TXN-01 verified no remaining main or fee rows');
      const transfers = await db.query(
        "SELECT count(*)::int AS n FROM transactions WHERE note='TXN-02' OR account_id IN ($1,$2)",
        [inputs.ledgerUsd, inputs.personalUsd]);
      assert.equal(transfers.rows[0].n, 0, 'TXN-02 left a rejected, duplicate or unpaired transfer');
      console.log(database, 'TXN-02 verified no mixed-currency or leftover transfers');
      const boundaries = await db.query(
        "SELECT count(*)::int AS n FROM transactions WHERE account_id=$1 AND (note='TXN-03' OR note LIKE 'TXN-04%')",
        [inputs.bank]);
      assert.equal(boundaries.rows[0].n, 0, 'TXN-03/04 left an invalid amount or a note transaction');
      console.log(database, 'TXN-03/04 verified no remaining boundary transactions');
      await verifyTransactionImports(db);
      console.log(database, 'IMP-02/03 verified disconnect, retry, duplicate rows and replay');
    }
    if (process.env.PARITY_SUITE === 'investments') {
      await verifyCSVImports(db);
      console.log(database, 'IMP-01 verified 10002 rows and no rejected sessions');
      await verifyOFXImports(db);
      console.log(database, 'OFX verified 4 sessions, 15 items and 6 audit records');
    }
    if (process.env.PARITY_SUITE === 'storage') {
      const jobs = await db.query('SELECT status FROM restic_backup_runs');
      assert.deepEqual(jobs.rows, [{ status: 'queued' }]);
      const audit = await db.query(`SELECT action FROM data_operation_audit_log
        WHERE action IN ('download_backup','restore_backup') AND result='success'`);
      assert.deepEqual(audit.rows, [{ action: 'restore_backup' }]);
      console.log(database, 'backup restored and Restic job still queued');
    }
    if (setupToken) {
      const admins = await db.query('SELECT email FROM users WHERE is_admin = 1');
      assert.deepEqual(admins.rows, [{ email: empty ? 'first@example.test' : 'admin@example.test' }]);
      const first = await db.query('SELECT completed_at > 0 AS closed, consumed_at > 0 AS consumed FROM system_bootstrap');
      assert.deepEqual(first.rows, [{ closed: true, consumed: Boolean(empty) }]);
      const keys = await db.query('SELECT user_id FROM passkey_credentials');
      assert.equal(keys.rowCount, empty ? 1 : 0);
      console.log(database, empty ? 'initial setup completed' : 'viewer cannot repeat setup');
    }
    if (process.env.PARITY_SUITE === 'providers') {
      const users = await db.query("SELECT id, google_id FROM users WHERE google_id <> '' ORDER BY id");
      const members = ['owner', 'viewer'];
      assert.deepEqual(users.rows, members.map((id) => ({ id, google_id: 'google-' + id })));
      const logins = await db.query("SELECT user_id, login_method FROM login_audit_logs ORDER BY user_id, login_method");
      assert.deepEqual(logins.rows, members.map((user_id) => ({ user_id, login_method: 'google' })));
      const refused = await db.query("SELECT email, login_method, failure_reason FROM login_attempt_logs WHERE failure_reason = 'google_account_mismatch'");
      assert.deepEqual(refused.rows, [{ email: 'owner@example.test', login_method: 'google', failure_reason: 'google_account_mismatch' }]);
      console.log(database, 'provider bindings, two successful logins and one mismatched Google account verified');
    }
    if (process.env.PARITY_SUITE === 'recovery') {
      await verifyRecovery(db);
      console.log(database, 'both accounts recovered, previous sessions and external access revoked');
    }
    if (process.env.PARITY_SUITE === 'passkeys') {
      const keys = await db.query('SELECT user_id, counter FROM passkey_credentials ORDER BY user_id');
      assert.deepEqual(keys.rows.map((r) => [r.user_id, Number(r.counter)]), [['owner', 1], ['viewer', 1]]);
      console.log(database, 'two signed logins verified');
    }
    if (process.env.PARITY_SUITE === 'oauth') {
      const grants = await db.query(`SELECT user_id, revoked_at > 0 AS revoked
        FROM mcp_oauth_tokens WHERE token_type = 'access' ORDER BY user_id`);
      assert.deepEqual(grants.rows, ['owner', 'viewer'].map((user_id) => ({ user_id, revoked: true })));
      console.log(database, 'both OAuth grants revoked');
    }
    console.log(database, rows.length, 'read-only denials audited');
  } finally {
    await db.end();
  }
}

try {
  await admin.connect();
  const inputs = await seed();
  await admin.query('CREATE DATABASE parity_a_test TEMPLATE parity_seed_test');
  await admin.query('CREATE DATABASE parity_b_test TEMPLATE parity_seed_test');
  const providerEnv = process.env.PARITY_SUITE === 'providers' ? createProviders() : {};
  const readPair = () => Promise.all(['parity_a_test', 'parity_b_test'].map((db) => snapshot(url + db)));
  const [seedA, seedB] = await readPair();
  assert.deepEqual(differences(seedA, seedB), [], 'Cloned databases must be identical before any requests');
  const left = await start('parity_a_test', providerEnv);
  const right = await start('parity_b_test', providerEnv);
  const cases = requestsFor(scenarios);
  // Keep the event loop available to the two local SMTP sinks.
  const runner = spawn(join(home, 'parity'), [], {
    cwd: repository, // 讀取現在的 asset_openapi.yaml
    stdio: ['pipe', 'inherit', 'inherit', 'pipe', ...(go ? [go.ids('parity_a_test'), go.ids('parity_b_test')] : [])], timeout: 180_000,
    env: { ...process.env, PARITY_RECEIPTS: '1', PARITY_NODE_SPEC: join(referenceDir(), 'asset_openapi.yaml') },
  });
  const stopped = once(runner, 'close');
  const fingerprints = text(runner.stdio[3]);
  runner.stdin.end(JSON.stringify({ left, right, inputs, cases, ...(go ? { goRoutes: go.groups } : {}),
    leftInputs: { photoRoot: join(home, 'parity_a_test', 'photos'), duplicateNotNullBytes: String(duplicateNotNullBytes) },
    rightInputs: { photoRoot: join(home, 'parity_b_test', 'photos') },
  }));
  const [[status], output] = await Promise.all([stopped, fingerprints]);
  // Exit 3 means HTTP parity passed but the responses violated OpenAPI.
  // --go 模式的回應差異也是 3，請求都已送完，繼續比對資料庫。
  // Preserve the failure while collecting the database and remaining suite results.
  if (status === 3) process.exitCode = 2;
  else assert.equal(status, 0, 'HTTP comparison failed');
  if (process.env.PARITY_SUITE === 'storage') {
    const dir = join(home, 'backups');
    const snapshots = readdirSync(dir);
    assert.equal(snapshots.length, 2);
    for (const name of snapshots) {
      assert.match(name, /^before-restore-\d{14}-[a-f0-9-]{36}\.apb$/);
      assert.equal(readFileSync(join(dir, name)).subarray(0, 4).toString(), 'APB1');
    }
  }
  const calls = ['ready'];
  if (process.env.PARITY_SUITE === 'admin') calls.push('ntp');
  if (process.env.PARITY_SUITE === 'identity') calls.push('push');
  if (process.env.PARITY_SUITE === 'recognition') calls.push('notice', 'notice', 'notice', 'receipt');
  if (process.env.PARITY_SUITE === 'storage') calls.push('manifest', 'manifest', 'archive');
  if (process.env.PARITY_SUITE === 'api') {
    for (let i = 0; i < 2; i++) calls.push('period', 'period', 'invoices');
  }
  for (const db of ['parity_a_test', 'parity_b_test']) {
    const recorded = readFileSync(join(home, db + '.calls'), 'utf8').trim().split('\n');
    if (process.env.PARITY_SUITE === 'investments') {
      // Different Next.js route bundles can cache the same monthly response separately.
      const expected = ['twse', 'tpex', 'quote', '2881', '0050', 'dividends', 'fx', 'holidays', 'recurring'].map((name) => 'market-' + name);
      assert.deepEqual(new Set(recorded), new Set(['ready', ...expected]), db + ' market providers');
    } else if (process.env.PARITY_SUITE === 'providers') {
      assert.deepEqual(recorded, ['ready', 'exchange-viewer', 'profile-viewer', 'link-owner', 'exchange-other', 'profile-other',
        'local-google-viewer', 'exchange-viewer', 'profile-viewer', 'local-google-owner', 'exchange-owner', 'profile-owner',
        'local-google-other', 'exchange-other', 'profile-other']);
    } else assert.deepEqual(recorded, calls, db + ' provider calls');
  }
  const recipients = { inviteLedgerMember: 'invitee@example.test', createAdminTestEmail: 'admin@example.test' };
  const expectedMail = scenarios.filter((c) => c.kind === 'success' && recipients[c.operation]).map((c) => recipients[c.operation]);
  for (const smtp of mail) assert.deepEqual(smtp.recipients(), expectedMail, 'local mail recipients');
  await checkViewer('parity_a_test', inputs);
  await checkViewer('parity_b_test', inputs);
  const [afterA, afterB] = await readPair();
  if (process.env.PARITY_SUITE === 'investments') {
    for (const tables of [afterA, afterB]) {
      verifyPerformanceAudits(tables.get('public.data_operation_audit_log').rows);
    }
  }
  if (duplicateNotNullBytes) {
    // 兩站獨立還原後，核對稽核紀錄的兩次備份。除了重複 SQL 與上一筆長度的位數，其他欄位必須相同。
    let adjustment = duplicateNotNullBytes;
    for (const action of ['mega_s4_backup', 'restore_backup']) {
      const [leftRow, rightRow] = [afterA, afterB].map((tables) => {
        const rows = tables.get('public.data_operation_audit_log').rows.filter((r) => r.action === action && r.result === 'success');
        assert.equal(rows.length, 1, action);
        return rows[0];
      });
      const old = JSON.parse(leftRow.metadata), current = JSON.parse(rightRow.metadata);
      assert.ok(Number.isSafeInteger(current.byteSize) && current.byteSize > 48);
      assert.equal(old.byteSize, current.byteSize + adjustment, action);
      adjustment += String(old.byteSize).length - String(current.byteSize).length;
      leftRow.metadata = JSON.stringify({ ...old, byteSize: current.byteSize });
    }
  }
  const [a, b, routed] = JSON.parse(output);
  const { decryptSecret } = await import('../../../lib/apiTokenCore.ts');
  const decrypt = (value) => decryptSecret(value, process.env.API_TOKEN_ENCRYPTION_KEY);
  const errors = [
    ...bindReceipts(afterA, seedA, [...a, ...mail[0].invitations], decrypt),
    ...bindReceipts(afterB, seedB, [...b, ...mail[1].invitations], decrypt),
    ...(go ? go.compare(afterA, afterB, cases) : differences(bindIDs(afterA, issued[0]), bindIDs(afterB, issued[1]))),
  ];
  go?.save(routed);
  for (const error of errors) console.error('DB-DIFF', process.env.PARITY_SUITE, error);
  if (errors.length) process.exitCode = 2;
  else console.log('DB-OK', process.env.PARITY_SUITE, afterA.size, 'tables');
} catch (error) {
  if (!go) throw error;
  // 檢查沒過時只留下原因。其他錯誤保留堆疊，那是工具本身的問題。
  const expected = error.code === 'ERR_ASSERTION' || error.code === 'GO_STATION';
  console.error('雙站比對中止：' + (expected ? error.message : error.stack));
  process.exitCode = 1;
} finally {
  await Promise.all(children.map(async (child) => {
    if (child.exitCode !== null || child.signalCode !== null) return;
    const closed = once(child, 'close');
    child.kill('SIGTERM');
    await closed;
  }));
  for (const smtp of mail) smtp.close();
  go?.close();
  await admin.end();
}
