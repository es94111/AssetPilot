import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { comparePlans, replayPlans } from './plan-summary.mjs';
import { diagnosePlans, explainReads, transactionRead, planCounters } from './plans.mjs';

const sql = 'SELECT amount FROM transactions WHERE user_id = $1';
const params = ['fixture-private'];
const scan = { 'Node Type': 'Seq Scan', 'Relation Name': 'transactions', 'Actual Rows': 7,
  'Actual Loops': 2, 'Rows Removed by Filter': 12, Filter: 'fixture-private', 'Shared Hit Blocks': 30 };
const example = { 'Planning Time': 0.6, 'Execution Time': 3.2,
  Plan: { 'Node Type': 'Aggregate', 'Shared Hit Blocks': 45, 'Shared Read Blocks': 1,
    'Temp Read Blocks': 2, 'Temp Written Blocks': 8,
    Plans: [scan, { ...scan, 'Relation Name': 'accounts' },
      { 'Node Type': 'Append', Plans: [{ ...scan, 'Node Type': 'Index Scan', 'Actual Loops': 0 }] }] } };

test('select only transaction reads, keeping bound parameters out of reports', () => {
  assert.deepEqual(transactionRead({ sql: '  ' + sql + '; ', params }), { sql, params });
  assert.ok(transactionRead({ sql: 'WITH a AS (SELECT * FROM "public"."transactions") SELECT * FROM a', params: [] }));
  for (const text of ['BEGIN', 'SELECT * FROM stock_transactions', 'SELECT * FROM login_sessions',
    'UPDATE transactions SET amount = 0', 'DELETE FROM transactions', 'SELECT 1']) {
    assert.equal(transactionRead({ sql: text, params }), null);
  }
  for (const text of [sql + '; SELECT 1', sql + ' FOR UPDATE',
    'WITH changed AS (DELETE FROM transactions RETURNING *) SELECT * FROM changed']) {
    assert.throws(() => transactionRead({ sql: text, params }));
  }
});

test('read buffers only at the root and preserve per-loop rows and skipped transaction scans', () => {
  const result = planCounters(sql, example);
  assert.match(result.id, /^[0-9a-f]{64}$/);
  assert.deepEqual(result, { id: result.id, planningMs: 0.6, executionMs: 3.2, sharedHits: 45,
    sharedReads: 1, tempReads: 2, tempWrites: 8, scans: [
      { kind: 'seq', rows: 7, loops: 2, removed: 12 },
      { kind: 'index', rows: 7, loops: 0, removed: 12 },
    ] });
  assert.doesNotMatch(JSON.stringify(result), /fixture-private|user_id|amount|transactions/i);
  for (const invalid of [{}, { ...example, 'Execution Time': -1 }, { ...example, 'Planning Time': 'private' },
    { ...example, Plan: { ...example.Plan, 'Shared Hit Blocks': 1.2 } },
    { ...example, Plan: { ...example.Plan, Plans: [{ ...scan, 'Actual Rows': null }] } }]) {
    assert.throws(() => planCounters(sql, invalid));
  }
});

function fakeClient(fail) {
  const calls = [];
  return {
    calls,
    async query(request) {
      calls.push(request);
      if (typeof request === 'string') return;
      if (fail) throw new Error('fixture-private');
      return { rows: [{ 'QUERY PLAN': [example] }] };
    },
  };
}

test('replay only bound reads inside a read-only transaction and roll back on errors', async () => {
  for (const fail of [false, true]) {
    const client = fakeClient(fail);
    const work = explainReads(client, [{ sql, params }]);
    if (fail) await assert.rejects(work);
    else assert.deepEqual(await work, [planCounters(sql, example)]);
    assert.equal(client.calls[0], 'BEGIN READ ONLY');
    assert.equal(client.calls.at(-1), 'ROLLBACK');
    const request = client.calls.find((item) => typeof item !== 'string');
    assert.equal(request.queryMode, 'extended');
    assert.equal(request.text, 'EXPLAIN (ANALYZE, BUFFERS, TIMING OFF, FORMAT JSON) ' + sql);
    assert.deepEqual(request.values, params);
  }
  for (const reads of [[], [{ sql: 'DELETE FROM transactions', params: [] }]]) {
    await assert.rejects(explainReads(fakeClient(false), reads));
  }
});

test('measure each route separately and reject extra IPC fields before printing anything private', async () => {
  const child = new EventEmitter();
  const record = planCounters(sql, example);
  let plans = [record];
  child.send = (command) => child.emit('message', command === 'begin-plans'
    ? { type: 'plans-ready' } : { type: 'plans', plans });
  const events = [];
  const args = { child, measure: async (name) => { events.push(name); },
    report: (kind, row) => events.push([kind, row]) };
  await diagnosePlans(args);
  assert.deepEqual(events, ['dashboard', 'transactions', 'reports'].flatMap((name) =>
    [name, ['plans', { name, plans }]]));
  for (const invalid of [[], [{ ...record, sql }], [{ ...record, scans: [{ ...record.scans[0], params }] }],
    [{ ...record, executionMs: null }], [{ ...record, id: 'private' }], [{ ...record, scans: [] }]]) {
    plans = invalid;
    events.length = 0;
    await assert.rejects(diagnosePlans(args));
    assert.deepEqual(events, ['dashboard']);
  }
});

const fixture = { event: 'fixture', mode: '--latency', total: 100000, users: 20 };
const routes = ['dashboard', 'transactions', 'reports'];
function runs(offset) {
  return [1, 2, 3].map((n) => [
    { ...fixture, mode: '--plans' },
    { event: 'ready', startupMs: 1, idleRssKiB: 2 },
    ...routes.map((name) => ({ event: 'warmup', name, ms: 1 })),
    ...routes.map((name) => ({ event: 'plans', name, plans: [
      { ...planCounters(sql, example), executionMs: offset + n },
      { ...planCounters(sql, example), executionMs: n === 1 ? 5 : 0 },
    ] })),
    { event: 'complete', mode: '--plans' },
  ]);
}

test('sum statement times within a request before taking the three-run median', () => {
  const before = runs(0), after = runs(10);
  const report = comparePlans(before, after, fixture);
  const dashboard = report.routes.dashboard;
  // Totals [6, 2, 3] have median 3. Summing per-statement medians would give 2.
  assert.deepEqual(dashboard.previous.executionMs, [6, 2, 3]);
  assert.equal(dashboard.previous.medianMs, 3);
  assert.equal(dashboard.current.medianMs, 13);
  assert.equal(dashboard.sameReads, true);
  assert.equal(dashboard.sameScans, true);
  after[2][5].plans[0].scans[0].kind = 'bitmap';
  after[1][6].plans[0].id = 'a'.repeat(64);
  const changed = comparePlans(before, after, fixture);
  assert.equal(changed.routes.dashboard.sameReads, true);
  assert.equal(changed.routes.dashboard.sameScans, false);
  assert.equal(changed.routes.transactions.sameReads, false);
  assert.notEqual(changed.sha256, report.sha256);
});

test('sum PostgreSQL times at microsecond precision', () => {
  const before = runs(0);
  before[0][5].plans[0].executionMs = 0.1;
  before[0][5].plans[1].executionMs = 0.2;
  const report = comparePlans(before, runs(10), fixture);
  assert.equal(report.routes.dashboard.previous.executionMs[0], 0.3);
  before[0][5].plans[0].planningMs = 0.0001;
  assert.throws(() => comparePlans(before, runs(10), fixture));
});

test('reject copied, incomplete, reordered or contaminated plan observations', () => {
  for (const change of [
    (r) => { r.pop(); },
    (r) => { r[2].pop(); },
    (r) => { r[0][0].mode = '--latency'; },
    (r) => { r[0][0].users--; },
    (r) => { r[1][5].name = 'reports'; },
    (r) => { r[2][6].plans[0].Filter = 'private'; },
    (r) => { r[0][7].plans = []; },
    (r) => { r[1][5].plans[0].scans[0].loops = -1; },
    (r) => { r[1] = structuredClone(r[0]); r[1][1].startupMs++; },
    (r) => { r[0] = runs(0)[0]; },
  ]) {
    const after = runs(10);
    change(after);
    assert.throws(() => comparePlans(runs(0), after, fixture));
  }
});

test('the recorded measurements support the scan counts and timings in PARITY.md', () => {
  const saved = JSON.parse(readFileSync(new URL('../node-plans.json', import.meta.url)));
  const { routes } = replayPlans(saved);
  for (const [name, previous, current, hits] of [
    ['dashboard', 32.787, 35.044, 10572],
    ['transactions', 14.497, 13.824, 2963],
    ['reports', 9.202, 9.240, 504],
  ]) {
    const route = routes[name];
    assert.equal(route.previous.medianMs, previous);
    assert.equal(route.current.medianMs, current);
    for (const side of [route.previous, route.current]) {
      assert.deepEqual(side.sharedHits, [hits, hits, hits]);
      for (const key of ['sharedReads', 'tempReads', 'tempWrites']) assert.deepEqual(side[key], [0, 0, 0]);
    }
  }
  for (const run of [...saved.previous, ...saved.current]) {
    const [dashboard, transactions, reports] = run.slice(5, 8);
    assert.deepEqual(dashboard.plans.at(-1).scans, [{ kind: 'index', rows: 275, loops: 1, removed: 8485 }]);
    assert.deepEqual(transactions.plans[0].scans, [{ kind: 'seq', rows: 100000, loops: 1, removed: 0 }]);
    assert.deepEqual(reports.plans[0].scans, [{ kind: 'bitmap', rows: 8220, loops: 1, removed: 0 }]);
  }
});

test('replay both builds, including individual reads that cannot change a route median', () => {
  const saved = JSON.parse(readFileSync(new URL('../node-plans.json', import.meta.url)));
  const summary = replayPlans(saved);
  assert.deepEqual(summary, saved.summary);
  for (const [name, count] of [['dashboard', 10], ['transactions', 2], ['reports', 2]]) {
    const route = summary.routes[name];
    assert.deepEqual(route.previous.statements, [count, count, count]);
    assert.deepEqual(route.current.statements, [count, count, count]);
    assert.equal(route.sameReads, true);
    assert.equal(route.sameScans, true);
  }
  for (const change of [
    (r) => { r.previous[2][6].plans[1].planningMs += 1; },
    (r) => { r.current[1][5].plans[0].scans[0].rows++; },
    (r) => { r.revisions.reverse(); },
    (r) => { r.current.pop(); },
    (r) => { r.summary.routes.reports.current.medianMs++; },
    (r) => { r.previous[1][0].extra = 'private'; },
  ]) {
    const changed = structuredClone(saved);
    change(changed);
    assert.throws(() => replayPlans(changed));
  }
});
