// Go 站的兩小時長測。用法（先執行 prepare.mjs up）：node server/testdata/benchmark/soak-go.mjs [分鐘數]
// 量測程式中途被停掉而站台還在時，用 soak-go.mjs --resume=<紀錄檔> 連回同一個程序做完剩下的部分，紀錄會標明中斷過。
//
// 容器限制 1 GiB（docker-compose.yml 建議的 mem_limit），會觸發 GOMEMLIMIT 自動設定。全部自動工作都由 Go 執行，
// 外部服務是替身。每分鐘換一位使用者讀三個頁面，並照固定的節奏加入寫入、匯出、匯入與備份。
// 每分鐘記兩筆：剛做完事（busy）與閒置約 30 秒後（idle）。逐行寫檔，中斷時看得出跑到第幾分鐘。
import assert from 'node:assert/strict';
import { createECDH, randomBytes } from 'node:crypto';
import { appendFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { Station, admin, copyDatabase, docker, goImage, machine, origin, s3, saved, state, stubCounts } from './lab.mjs';

// --fast=<輪數> 做同樣的工作但不等待，每 20 輪強制回收後取樣，用來分辨洩漏與還沒歸還的記憶體。
const fast = Number(/^--fast=(\d+)$/.exec(process.argv[2] ?? '')?.[1] ?? 0);
const resume = process.argv[2]?.startsWith('--resume=') ? process.argv[2].slice(9) : '';
const earlier = resume ? readFileSync(resume, 'utf8').trim().split('\n').map((l) => JSON.parse(l)) : [];
const minutes = resume ? earlier[0].minutes : fast ? 120 : Number(process.argv[2] || 120);
assert.ok(Number.isInteger(minutes) && minutes >= 1 && minutes <= 240);
const { base, heavy } = saved();
const stamp = resume ? /soak-\d+-(.+)\.jsonl$/.exec(resume)[1] : new Date().toISOString().replace(/[:.]/g, '');
const results = join(state, 'results');
mkdirSync(results, { recursive: true });
const output = join(results, `soak-${fast ? 'fast' + fast : minutes}-${stamp}.jsonl`);
function report(event, fields) {
  const line = JSON.stringify({ event, at: new Date().toISOString(), ...fields });
  appendFileSync(output, line + '\n');
  console.log(line);
}

const repository = {
  RESTIC_REPOSITORY: `s3:https://${s3.host}/${s3.bucket}/assetpilot`, RESTIC_PASSWORD: s3.password,
  AWS_ACCESS_KEY_ID: s3.key, AWS_SECRET_ACCESS_KEY: s3.secret, AWS_DEFAULT_REGION: s3.region, SSL_CERT_FILE: '/certs/ca.pem',
};
const settings = {
  ASSETPILOT_RESTIC_ENDPOINT: 'https://' + s3.host, ASSETPILOT_RESTIC_REGION: s3.region, ASSETPILOT_RESTIC_BUCKET: s3.bucket,
  ASSETPILOT_RESTIC_ACCESS_KEY_ID: s3.key, ASSETPILOT_RESTIC_SECRET_ACCESS_KEY: s3.secret, ASSETPILOT_RESTIC_PASSWORD: s3.password,
};
const environment = (fields) => Object.entries(fields).flatMap(([k, v]) => ['-e', k + '=' + v]);
if (!resume) try {
  docker('run', '--rm', '--network', 'ap49-net', '-v', join(state, 'certs') + ':/certs:ro', ...environment(repository), '--entrypoint', 'restic', goImage,
    '--no-cache', '-o', 's3.bucket-lookup=path', 'init');
} catch (err) { if (!/already/.test(String(err.stderr))) throw err; }

const database = 'run_soak';
if (!resume) await copyDatabase(database, 'bench_heavy');
const db = await admin(database);
const station = new Station('soak'); // 名稱和比較用的 go 分開，長測期間才能另外看查詢計畫
let calls = 0;
// 每個人每 15 分鐘換一個來源 IP，不會碰到單一 IP 600 次的上限。
async function call(user, method, path, { body, expect = 200, ledger } = {}) {
  const token = user === 'admin' ? base.users[0] : heavy[user] ?? base.users[user];
  const res = await fetch(station.base + path, {
    method, signal: AbortSignal.timeout(120000), body: body === undefined ? undefined : JSON.stringify(body),
    headers: { Cookie: 'authToken=' + token, Origin: origin, 'Content-Type': 'application/json',
      'X-Forwarded-For': `10.40.${Math.floor(calls++ / 200) % 250}.${1 + (typeof user === 'number' ? user : 100)}`, ...(ledger ? { 'X-Ledger-Id': ledger } : {}) },
  });
  const content = Buffer.from(await res.arrayBuffer());
  assert.equal(res.status, expect, `${method} ${path} ${res.status} ${content.subarray(0, 300)}`);
  return /json/.test(res.headers.get('content-type') || '') ? JSON.parse(content) : { bytes: content.length };
}

const day = (offset) => new Date(Date.now() + offset * 86400000).toISOString().slice(0, 10);

async function prepareJobs() {
  await call('jobs', 'POST', '/api/user/webhooks', { expect: 201, body: { url: 'https://hooks.example.com/bench', events: ['transaction.created', 'transaction.updated', 'transaction.deleted'] } });
  await call('jobs', 'POST', '/api/push/subscriptions', { body: { endpoint: 'https://updates.push.services.mozilla.com/wpush/v2/bench',
    keys: { p256dh: createECDH('prime256v1').generateKeys().toString('base64url'), auth: randomBytes(16).toString('base64url') } } });
  await call('jobs', 'PUT', '/api/push/preferences', { body: { bill_due: true, budget_exceeded: true, dividend: true } });
  await call('jobs', 'POST', '/api/budgets', { body: { amount: 1, categoryId: 'jobs-cat-1', yearMonth: day(0).slice(0, 7) } });
  await call('jobs', 'POST', '/api/user/report-schedules', { expect: 201, body: { freq: 'daily', hour: 0, minute: 0 } });
  await call('admin', 'PUT', '/api/database/restic', { body: { enabled: true, intervalHours: 1, retentionDays: 14, minimumSnapshots: 8 } });
}

const errors = [];
const attempt = async (name, work) => { try { await work(); } catch (err) { errors.push(name + ': ' + String(err.message).slice(0, 300)); } };

// minuteWork 是一分鐘份的操作。自動工作多半由請求觸發，所以也用資料庫把到期時間調回來，讓它們每隔幾分鐘就真的做一次。
async function minuteWork(minute) {
  const user = minute % 20;
  for (const path of ['/api/dashboard?yearMonth=2026-11', '/api/transactions?page=1&limit=15', '/api/reports?type=expense&from=2026-11-01&to=2026-11-30']) {
    await call(user, 'GET', path, { ledger: 'benchmark' });
  }
  const made = await call('jobs', 'POST', '/api/transactions', { expect: 201, body: { type: 'expense', amount: 10 + minute, date: day(0), categoryId: 'jobs-cat-1', accountId: 'jobs-acc-1', note: '長測' } })
    .catch((err) => { errors.push(String(err.message).slice(0, 300)); });
  const id = made?.id ?? made?.transaction?.id;
  if (id) await attempt('delete', () => call('jobs', 'DELETE', '/api/transactions/' + id));
  for (const path of ['/api/stocks', '/api/accounts', '/api/dashboard']) await call('jobs', 'GET', path);
  await call('many', 'GET', '/api/accounts');
  await call('many', 'GET', '/api/goals');
  if (minute % 5 === 1) {
    await attempt('recurring', () => call('jobs', 'POST', '/api/recurring', { body: { type: 'expense', amount: 5, categoryId: 'jobs-cat-1', accountId: 'jobs-acc-1', frequency: 'daily', startDate: day(-3), note: '固定' } }));
    await attempt('stock-recurring', () => call('jobs', 'POST', '/api/stock-recurring', { body: { stockId: 'jobs-stock-' + (1 + (minute % 20)), amount: 5000, frequency: 'daily', startDate: day(-3) } }));
    await db.query('DELETE FROM web_push_send_log'); // 同一則推播只送一次，清掉紀錄才會再送
    await db.query('UPDATE report_schedules SET last_run=0');
    await db.query('UPDATE system_settings SET stock_auto_update_last_run=0');
    await Promise.all(Array.from({ length: 20 }, (_, i) => call(i, 'GET', '/api/dashboard?yearMonth=2026-11', { ledger: 'benchmark' })));
  }
  if (minute % 10 === 2) await call('admin', 'GET', '/api/transactions/export?format=csv', { ledger: 'benchmark' });
  if (minute % 15 === 3) await attempt('restic', () => call('admin', 'POST', '/api/database/restic', { expect: 202 }));
  if (minute % 20 === 4) await call('admin', 'GET', '/api/transactions/export?format=xlsx', { ledger: 'benchmark' });
  if (minute % 20 === 9) await call('heavy', 'GET', '/api/account/data-bundle');
  if (minute % 20 === 14) await call('admin', 'POST', '/api/database/export', { body: { passphrase: 'benchmark-passphrase-0001' } });
  if (minute % 20 === 18) await call('investor', 'GET', '/api/stock-performance?market=US&from=2023-12-24&to=2026-12-22');
}

async function sample() {
  const { rows } = await db.query(`SELECT count(*)::int AS n, count(*) FILTER (WHERE state='active')::int AS active FROM pg_stat_activity
    WHERE datname=current_database() AND pid<>pg_backend_pid() AND backend_type='client backend'`);
  return { memory: station.memory(), group: station.group(), runtime: await station.runtime(), connections: rows[0].n, active: rows[0].active };
}

async function profile(name) {
  for (const kind of ['heap', 'goroutine']) {
    const res = await fetch(`http://${station.ip}:6060/debug/pprof/${kind}${kind === 'goroutine' ? '?debug=1' : ''}`);
    writeFileSync(join(results, `soak-${stamp}-${name}.${kind}`), Buffer.from(await res.arrayBuffer()));
  }
}

try {
  let first = 0;
  if (resume) {
    const last = earlier.at(-1);
    assert.ok(['busy', 'idle'].includes(last.event), '這份紀錄已經結束');
    first = last.minute + 1;
    const processMinutes = Math.round((Date.now() - station.attach()) / 60000);
    if (last.event === 'busy') report('idle', { minute: last.minute, resumed: true, ...await sample() });
    report('resumed', { afterMinute: last.minute, stoppedAt: last.at, processMinutes });
  } else {
    const started = await station.start(database, { token: base.users[0], memory: '1g', extra: environment(settings) });
    await prepareJobs();
    report('begin', { minutes, ...started, sample: await sample(), limitLog: station.logs().split('\n').find((l) => l.includes('記憶體上限')) });
  }
  for (let n = 0; n <= fast && fast; n++) {
    await minuteWork(n);
    if (n % 20) continue;
    await delay(2000);
    await station.runtime('?gc=1');
    report('collected', { cycle: n, load: await machine(200), ...await sample(), ...(errors.length ? { errors: errors.splice(0) } : {}) });
  }
  const start = performance.now() - first * 60000;
  for (let minute = first; !fast && minute <= minutes; minute++) {
    const due = start + minute * 60000;
    while (performance.now() < due) await delay(Math.ceil(due - performance.now()));
    const late = Math.round(performance.now() - due);
    const began = performance.now();
    await minuteWork(minute);
    report('busy', { minute, late, workMs: Math.round(performance.now() - began), load: await machine(200), ...await sample(), ...(errors.length ? { errors: errors.splice(0) } : {}) });
    if (minute % 30 === 5 || minute === minutes) await profile('m' + minute);
    if (minute === minutes) break;
    while (performance.now() < due + 55000) await delay(Math.max(1, Math.min(1000, due + 55000 - performance.now())));
    report('idle', { minute, ...await sample() });
  }
  const jobs = {};
  for (const [name, sql] of Object.entries({
    restic: "SELECT status, count(*)::int n FROM restic_backup_runs GROUP BY 1", webhook: "SELECT status, count(*)::int n FROM webhook_deliveries GROUP BY 1",
    reports: "SELECT last_summary AS status, 1 AS n FROM report_schedules", recurring: "SELECT 'generated' AS status, count(*)::int n FROM transactions WHERE source_recurring_id<>''",
    stockRecurring: "SELECT 'generated' AS status, count(*)::int n FROM stock_transactions WHERE recurring_plan_id<>''", push: "SELECT send_status AS status, count(*)::int n FROM web_push_send_log GROUP BY 1",
    stockPrice: "SELECT stock_auto_update_last_summary AS status, 1 AS n FROM system_settings" })) {
    jobs[name] = (await db.query(sql)).rows;
  }
  const levels = docker('logs', station.name).split('\n').map((l) => { try { return JSON.parse(l); } catch { return {}; } }).filter((l) => l.level === 'ERROR' || l.level === 'WARN');
  report('complete', { minutes, jobs, outside: await stubCounts(), warnings: Object.entries(Object.groupBy(levels, (l) => l.level + ' ' + l.msg)).map(([k, v]) => [k, v.length, v[0]]) });
} catch (err) {
  report('failed', { message: String(err.stack), logs: station.logs().slice(-3000) });
  process.exitCode = 1;
} finally {
  station.stop();
  await db.end();
}
process.exit();
