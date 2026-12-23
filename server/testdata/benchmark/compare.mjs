// Node 與 Go 交錯量測。用法（先執行 prepare.mjs up）：
//   node server/testdata/benchmark/compare.mjs core|heavy [--smoke] [--only=go|node]
// 順序是 A、B、B、A 重複兩次，每站各 4 輪。每一輪都從資料庫範本複製一份新的，並重新啟動站台。
// 結果逐行寫到 ~/bench-ap49/results/<模式>-<時間>.jsonl，中斷時看得出跑到哪裡。
import assert from 'node:assert/strict';
import { appendFileSync, mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { Worker } from 'node:worker_threads';
import { Station, admin, copyDatabase, machine, origin, saved, state } from './lab.mjs';
import { distribution, median } from './metrics.mjs';

const mode = process.argv[2];
const smoke = process.argv.includes('--smoke');
const only = process.argv.find((a) => a.startsWith('--only='))?.slice(7);
assert.ok(['core', 'heavy'].includes(mode), '用法：compare.mjs core|heavy');
const { base, heavy } = saved();
mkdirSync(join(state, 'results'), { recursive: true });
const output = join(state, 'results', `${mode}${smoke ? '-smoke' : ''}-${new Date().toISOString().replace(/[:.]/g, '')}.jsonl`);
function report(event, fields) {
  const line = JSON.stringify({ event, at: new Date().toISOString(), ...fields });
  appendFileSync(output, line + '\n');
  console.log(line.length > 400 ? line.slice(0, 400) + '…' : line);
}

const paths = {
  dashboard: '/api/dashboard?yearMonth=2026-11',
  transactions: '/api/transactions?page=1&limit=15',
  reports: '/api/reports?type=expense&from=2026-11-01&to=2026-11-30',
};
// 每位使用者有自己的來源 IP。限流是每個 IP 15 分鐘 600 次，額度快用完就換下一段位址，相當於換一個人。
let sent = 0;
const address = (user) => `10.${1 + Math.floor(sent++ / 8000)}.${user}.${1 + (Math.floor(sent / 20) % 200)}`;
const headersFor = (token, user, ledger = 'benchmark') => ({
  Cookie: 'authToken=' + token, 'X-Forwarded-For': address(user), Origin: origin, ...(ledger ? { 'X-Ledger-Id': ledger } : {}),
});

async function open(station, name, user) {
  const start = performance.now();
  const res = await fetch(station.base + paths[name], { headers: headersFor(base.users[user], user), signal: AbortSignal.timeout(600000) });
  const text = await res.text();
  const ms = performance.now() - start;
  assert.equal(res.status, 200, name + ' ' + res.status + ' ' + text.slice(0, 200));
  const data = JSON.parse(text);
  if (name === 'transactions') assert.ok(data.total === base.total && data.items.length === 15);
  else assert.equal(name === 'dashboard' ? data.expense : data.total, base.november);
  return ms;
}

// calm 等電腦閒下來才開始一輪，最多等 15 分鐘。其他人的測試常把處理器用滿，那時量到的是搶處理器，不是程式的快慢。
async function calm() {
  const start = performance.now();
  for (let quiet = 0; quiet < 3 && performance.now() - start < (smoke ? 5000 : 900000);) {
    quiet = (await machine(1000)).busyPercent < 35 ? quiet + 1 : 0;
  }
  return Math.round((performance.now() - start) / 1000);
}

async function latency(station, leg) {
  for (const name of Object.keys(paths)) {
    for (const clients of [1, 20]) {
      const load = await machine(300);
      const ms = [];
      const waves = clients === 1 ? (smoke ? 20 : 60) : (smoke ? 1 : 6);
      for (let i = 0; i < waves; i++) {
        ms.push(...await Promise.all(Array.from({ length: clients }, (_, u) => open(station, name, clients === 1 ? i % 20 : u))));
      }
      report('latency', { ...leg, name, clients, load, ...distribution(ms), ms: ms.map((v) => Math.round(v * 100) / 100) });
    }
  }
}

function send(station, { path, token, user, ledger, headers, method, body, bodyFile, keep }) {
  return new Promise((resolve, reject) => {
    const worker = new Worker(new URL('./heavy-client.mjs', import.meta.url), { workerData: {
      url: station.base + path, headers: { ...headersFor(token, user, ledger), ...headers }, method, body, bodyFile, keep } });
    worker.once('message', resolve);
    worker.once('error', reject);
  });
}

// during 送出重操作，25 毫秒後讓另一個人開始不斷重新整理儀表板，直到重操作完成。
// waits 只算重操作結束前送出的請求。第一筆就是「匯出中剛好有人打開網站」要等多久。
async function during(station, leg, op) {
  const idle = [];
  for (let i = 0; i < 8; i++) idle.push(await open(station, 'dashboard', 1 + i));
  const load = await machine(300);
  const before = station.memory().rssKiB;
  let peak = before;
  let running = true;
  const watch = (async () => { while (running) { peak = Math.max(peak, station.memory().rssKiB); await delay(50); } })();
  const heavyDone = send(station, op).finally(() => { running = false; });
  await delay(25);
  const waits = [];
  for (let i = 0; running && i < 2000; i++) {
    waits.push(await open(station, 'dashboard', 1 + (i % 18)));
    await delay(50);
  }
  const result = await heavyDone;
  await watch;
  assert.equal(result.status, op.status ?? 200, op.name + ' ' + result.status + ' ' + result.text);
  op.check?.(result);
  report('during', { ...leg, name: op.name, load, ms: result.ms, firstByteMs: result.firstByteMs, bytes: result.bytes, idle, waits,
    idleMedian: median(idle), waitFirst: waits[0], waitMedian: median(waits), waitMax: Math.max(...waits), beforeRssKiB: before, peakRssKiB: peak });
  return result;
}

const csv = { name: 'csv', path: '/api/transactions/export?format=csv', check: (r) => assert.equal(r.lines, base.total + 1) };

function importBody() {
  const rows = Array.from({ length: 10000 }, (_, i) => ({
    date: `2026-${String(1 + (i % 12)).padStart(2, '0')}-${String(1 + (i % 28)).padStart(2, '0')}`, type: '支出', category: '分類 ' + (1 + (i % 10)),
    amount: 1 + (i % 997), account: '帳戶 ' + (1 + (i % 5)), note: '匯入 ' + i,
  }));
  return JSON.stringify({ rows, autoCreate: false });
}

async function heavyOperations(station, leg, database) {
  const reader = { token: base.users[0], user: 30 };
  const own = (id, user) => ({ token: heavy[id], user, ledger: '' });
  await during(station, leg, { ...csv, ...reader });
  await during(station, leg, { name: 'xlsx-year', path: '/api/transactions/export?format=xlsx&dateFrom=2026-01-01&dateTo=2026-12-31', ...reader });
  await during(station, leg, { name: 'performance', path: '/api/stock-performance?market=US&from=2023-12-24&to=2026-12-22', ...own('investor', 31),
    check: (r) => assert.ok(r.bytes > 10000) });
  await during(station, leg, { name: 'performance-xlsx', path: '/api/stock-performance?market=US&from=2023-12-24&to=2026-12-22&format=xlsx', ...own('investor', 31) });
  await during(station, leg, { name: 'import', path: '/api/transactions/import', method: 'POST', body: importBody(), ...own('importer', 32),
    headers: { 'Content-Type': 'application/json' }, check: (r) => assert.equal(JSON.parse(r.text).imported, 10000, r.text) });
  await during(station, leg, { name: 'backup', path: '/api/database/export', method: 'POST', body: JSON.stringify({ passphrase: 'benchmark-passphrase-0001' }),
    ...reader, ledger: '', headers: { 'Content-Type': 'application/json' }, check: (r) => assert.ok(r.bytes > 1e6) });
  const bundle = await during(station, leg, { name: 'bundle-export', path: '/api/account/data-bundle', ...own('heavy', 33), keep: true, check: (r) => assert.ok(r.bytes > 1e6) });
  const file = join(state, station.kind + '-bundle.zip');
  writeFileSync(file, bundle.content);
  const client = await admin(database);
  await client.query("DELETE FROM transactions WHERE user_id='heavy'");
  await client.end();
  await during(station, leg, { name: 'bundle-restore', path: '/api/account/data-bundle', method: 'POST', bodyFile: file, ...own('heavy', 33),
    headers: { 'Content-Type': 'application/zip' }, check: (r) => assert.equal(JSON.parse(r.text).perTable.transactions.inserted, 100000, r.text) });
}

const order = smoke ? ['go', 'node'] : ['node', 'go', 'go', 'node', 'node', 'go', 'go', 'node'];
report('begin', { mode, order, fixture: base.fixture, total: base.total, node: process.version });
const rounds = {};
for (const kind of order.filter((k) => !only || k === only)) {
  const leg = { kind, round: rounds[kind] = (rounds[kind] ?? 0) + 1 };
  const database = 'run_' + kind;
  await copyDatabase(database, 'bench_' + mode);
  const station = new Station(kind);
  try {
    const waitedSeconds = await calm();
    const load = await machine();
    const started = await station.start(database, { token: base.users[0] });
    await delay(3000);
    report('start', { ...leg, waitedSeconds, load, ...started, idle: station.memory() });
    for (let i = 0; i < 5; i++) for (const name of Object.keys(paths)) await open(station, name, i);
    if (mode === 'core') {
      await latency(station, leg);
      for (let i = 0; i < (smoke ? 1 : 3); i++) await during(station, leg, { ...csv, token: base.users[0], user: 30 });
    } else await heavyOperations(station, leg, database);
    await delay(3000);
    report('after', { ...leg, memory: station.memory(), errors: station.logs().split('\n').filter((l) => /"level":"ERROR"|Error:/.test(l)).slice(0, 5) });
  } catch (err) {
    report('failed', { ...leg, message: String(err.stack), logs: station.logs().slice(-3000) });
    process.exitCode = 1;
    break;
  } finally { station.stop(); }
}
report('complete', { output });
process.exit();
