import assert from 'node:assert/strict';

// Scope the fault to our own transaction and to the cloned, disposable
// PostgreSQL databases. The sequence survives rollback, so a retry can succeed.
export function installImportFault(db) {
  assert.equal(process.env.PARITY_SUITE, 'core');
  db.run('CREATE SEQUENCE parity_import_attempt');
  db.runPostgresSql(`CREATE FUNCTION parity_disconnect_import() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN
      IF current_database() NOT IN ('parity_a_test', 'parity_b_test') THEN
        RAISE EXCEPTION 'unexpected import test database';
      END IF;
      IF NOT EXISTS (SELECT 1 FROM transactions WHERE user_id = NEW.user_id AND note = 'imp02-first') THEN
        RAISE EXCEPTION 'first import row missing';
      END IF;
      IF nextval('parity_import_attempt') = 1 THEN
        PERFORM pg_terminate_backend(pg_backend_pid());
      END IF;
      RETURN NEW;
    END;
    $$`);
  db.runPostgresSql(`CREATE TRIGGER parity_import_fault AFTER INSERT ON transactions
    FOR EACH ROW WHEN (NEW.note = 'imp02-second') EXECUTE FUNCTION parity_disconnect_import()`);
}

export function withTransactionImports(request) {
  const row = (amount, note) => ({ ...request.body.rows[0], amount: String(amount), note });
  const batch = [row(101, 'imp02-first'), row(102, 'imp02-second'), row(103, 'imp02-third')];
  const mixed = [row(31, 'imp03-a'), row(31, 'imp03-a'), row(-1, 'imp03-invalid'), row(32, 'imp03-b')];
  const extra = (suffix, rows, expectStatus, expect) => ({
    ...request, name: 'importTransactions/' + suffix, body: { rows }, expectStatus, expect,
  });
  const badRow = { '/errors/0/row': 4, '/errors/0/reason': '金額無效' };
  return [
    request,
    extra('imp02-disconnect', batch, 500, { '/error': '匯入失敗', '/failedAt': 'writing' }),
    extra('imp02-retry', batch, 200, { '/imported': 3, '/skipped': 0, '/errors': [] }),
    extra('imp03-duplicate', mixed, 200, { '/imported': 3, '/skipped': 1, ...badRow }),
    extra('imp03-replay', mixed, 200, { '/imported': 0, '/skipped': 4, ...badRow }),
  ];
}

export async function verifyTransactionImports(db) {
  const probe = await db.query('SELECT last_value::text FROM parity_import_attempt');
  assert.equal(probe.rows[0].last_value, '2');
  const saved = await db.query(`SELECT note, amount::text FROM transactions
    WHERE note LIKE 'imp02-%' OR note LIKE 'imp03-%' ORDER BY note`);
  assert.deepEqual(saved.rows, [
    { note: 'imp02-first', amount: '101' },
    { note: 'imp02-second', amount: '102' },
    { note: 'imp02-third', amount: '103' },
    { note: 'imp03-a', amount: '31' }, // 檔案裡有兩筆相同的，都要寫入
    { note: 'imp03-a', amount: '31' },
    { note: 'imp03-b', amount: '32' },
  ]);
  const audit = await db.query(`SELECT result, metadata FROM data_operation_audit_log
    WHERE action = 'import_transactions'`);
  const results = audit.rows.map(({ result, metadata }) => {
    const data = JSON.parse(metadata);
    return result === 'failed' ? [result, data.rows, data.failure_stage]
      : [result, data.rows, data.imported, data.skipped, data.errors];
  });
  assert.deepEqual(results.sort(), [
    ['failed', 3, 'writing'],
    ['success', 1, 1, 0, 0],
    ['success', 3, 3, 0, 0],
    ['success', 4, 0, 4, 1],
    ['success', 4, 3, 1, 1],
  ]);
}
