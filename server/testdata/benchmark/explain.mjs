// 找出最慢的 API 與它們的查詢計畫。用法（先執行 prepare.mjs up）：node server/testdata/benchmark/explain.mjs
//
// 對每個 API：量 7 次時間取中位數，用 pg_stat_statements 算一次請求送出幾句 SQL、花多少時間，
// 最慢的 12 個用 pprof 看 Go 自己的計算，最慢的 14 個打開 auto_explain，取得正式程式實際送出的查詢的 EXPLAIN (ANALYZE, BUFFERS)。只讀，不改資料。
import assert from 'node:assert/strict';
import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { Station, admin, command, copyDatabase, machine, origin, saved, state } from './lab.mjs';
import { median } from './metrics.mjs';

const { base, heavy } = saved();
const database = 'run_explain';
await copyDatabase(database, 'bench_heavy');
const db = await admin(database);
await db.query('CREATE EXTENSION IF NOT EXISTS pg_stat_statements');
const people = { reader: [base.users[0], 'benchmark'], many: [heavy.many, ''], investor: [heavy.investor, ''], heavy: [heavy.heavy, ''], admin: [base.users[0], ''] };
const calls = [
  ['reader', '/api/dashboard?yearMonth=2026-11'], ['reader', '/api/dashboard'], ['reader', '/api/transactions?page=1&limit=15'],
  ['reader', '/api/transactions?page=6000&limit=15'], ['reader', '/api/transactions?page=1&limit=15&keyword=12345'],
  ['reader', '/api/reports?type=expense&from=2026-11-01&to=2026-11-30'], ['reader', '/api/reports?type=expense&from=2026-01-01&to=2026-12-31'],
  ['reader', '/api/reports?type=expense&from=2026-01-01&to=2026-12-31&include=infoBoard'], ['reader', '/api/reports/export?type=expense&from=2026-01-01&to=2026-12-31'],
  ['reader', '/api/calendar?view=month&date=2026-11-01'], ['reader', '/api/accounts'], ['reader', '/api/budgets?yearMonth=2026-11'], ['reader', '/api/categories'],
  ['reader', '/api/tags/stats'], ['reader', '/api/recurring'], ['reader', '/api/recurring/suggestions'], ['reader', '/api/transactions/suggestions?note=%E6%B8%AC%E8%A9%A6'],
  ['reader', '/api/transactions/export?format=csv'], ['reader', '/api/invoices'], ['heavy', '/api/accounts'], ['heavy', '/api/account/data-bundle'],
  ['many', '/api/accounts'], ['many', '/api/goals'], ['many', '/api/accounts/many-acc-1'], ['many', '/api/dashboard'], ['many', '/api/accounts/export'], ['many', '/api/repayment-plans'],
  ['investor', '/api/stocks'], ['investor', '/api/stock-transactions'], ['investor', '/api/stock-dividends'], ['investor', '/api/stock-realized'],
  ['investor', '/api/stock-realized-pl'], ['investor', '/api/stock-performance?market=US&from=2023-12-24&to=2026-12-22'],
  ['admin', '/api/admin/users'], ['admin', '/api/admin/data-audit'], ['admin', '/api/user/login-audit'], ['admin', '/api/account/sessions'],
];
let n = 0;
async function get(station, who, path) {
  const [token, ledger] = people[who];
  const start = performance.now();
  const res = await fetch(station.base + path, { headers: { Cookie: 'authToken=' + token, Origin: origin, 'X-Forwarded-For': '10.60.' + (n++ >> 8) + '.' + (n % 250), ...(ledger ? { 'X-Ledger-Id': ledger } : {}) } });
  const bytes = (await res.arrayBuffer()).byteLength;
  return { ms: performance.now() - start, status: res.status, bytes };
}

const statements = `SELECT queryid::text AS id, calls::int, rows::int, round(total_exec_time::numeric,2)::float AS ms, shared_blks_hit::int + shared_blks_read::int AS blocks, query
  FROM pg_stat_statements WHERE dbid=(SELECT oid FROM pg_database WHERE datname=current_database()) AND query NOT LIKE '%pg_stat_statements%' ORDER BY total_exec_time DESC`;
const results = join(state, 'results');
mkdirSync(results, { recursive: true });
const out = ['go', 'node'].map((kind) => ({ kind, station: new Station(kind), list: [] }));
const [go] = out;
try {
  for (const { station } of out) {
    await station.start(database, { token: base.users[0] });
    for (const [who, path] of calls) await get(station, who, path);
  }
  for (const [n, [who, path]] of calls.entries()) {
    for (const { station, list } of n % 2 ? out.toReversed() : out) { // 兩站緊接著各量一次，忙碌程度才接近
      const timings = [];
      let last;
      await get(station, who, path);
      const load = await machine(200);
      await db.query('SELECT pg_stat_statements_reset()');
      for (let i = 0; i < 7; i++) timings.push((last = await get(station, who, path)).ms);
      const { rows } = await db.query(statements);
      list.push({ who, path, load, status: last.status, bytes: last.bytes, ms: Math.round(median(timings) * 10) / 10,
        sql: { count: Math.round(rows.reduce((a, r) => a + r.calls, 0) / 7), ms: Math.round(rows.reduce((a, r) => a + r.ms, 0) / 7 * 10) / 10 },
        top: rows.slice(0, 6).map((r) => ({ ...r, calls: r.calls / 7, ms: r.ms / 7, blocks: Math.round(r.blocks / 7), query: r.query.replace(/\s+/g, ' ').slice(0, 1500) })) });
    }
  }
  go.list.sort((a, b) => b.ms - a.ms);
  // 最慢的幾個另外取 CPU 與記憶體配置的剖析，看 Go 自己的計算花在哪裡。
  for (const [n, { who, path }] of go.list.slice(0, 12).entries()) {
    const profile = (kind, query) => fetch(`http://${go.station.ip}:6060/debug/pprof/${kind}?${query}`).then(async (r) => Buffer.from(await r.arrayBuffer()));
    let running = true;
    const both = Promise.all([profile('profile', 'seconds=5'), profile('allocs', 'seconds=5')]).finally(() => { running = false; });
    let requests = 0;
    for (; running; requests++) await get(go.station, who, path);
    const [cpu, allocs] = await both;
    writeFileSync(join(results, `top-${n}.cpu`), cpu);
    writeFileSync(join(results, `top-${n}.allocs`), allocs);
    Object.assign(go.list[n], { profile: 'top-' + n, profiledRequests: requests });
  }
  // 重新啟動站台，新連線才會載入 auto_explain。
  for (const { station } of out) station.stop();
  await db.query(`ALTER DATABASE ${database} SET session_preload_libraries='auto_explain'`);
  for (const [k, v] of Object.entries({ log_min_duration: '5ms', log_analyze: 'on', log_buffers: 'on', log_timing: 'on' })) await db.query(`ALTER DATABASE ${database} SET auto_explain.${k}='${v}'`);
  await go.station.start(database, { token: base.users[0] });
  const plans = [];
  for (const { who, path } of go.list.slice(0, 14)) {
    await get(go.station, who, path);
    const since = new Date().toISOString();
    await get(go.station, who, path);
    const { stdout, stderr } = await command('docker', ['logs', '--since', since, 'ap49-pg'], { maxBuffer: 1 << 28 });
    plans.push('######## ' + who + ' ' + path + '\n' + stdout + stderr);
  }
  writeFileSync(join(results, 'plans.txt'), plans.join('\n'));
} finally {
  for (const { station } of out) if (station.data) station.stop();
  await db.query(`ALTER DATABASE ${database} RESET ALL`);
}
for (const o of out) delete o.station;
writeFileSync(join(state, 'results', 'explain.json'), JSON.stringify(out, null, 1));
for (const row of go.list) {
  const other = out[1].list.find((r) => r.path === row.path && r.who === row.who);
  assert.ok(other);
  console.log([row.who, row.path.slice(0, 70), row.status === other.status ? row.status : row.status + '≠' + other.status, 'Go', row.ms, 'SQL', row.sql.count, row.sql.ms, 'Node', other.ms, 'SQL', other.sql.count, other.sql.ms].join('\t'));
}
await db.end();
process.exit();
