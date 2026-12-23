// Node 與 Go 交錯量測。用法（先執行 prepare.mjs up）：
//   node server/testdata/benchmark/compare.mjs core|heavy [--smoke] [--only=go|node] [--pair=old,go] [--ops=csv,import]
// 共 4 輪，每輪兩站都從資料庫範本複製一份新的並重新啟動，然後同時開著，每個項目緊接著各量一次。
// 誰先量依 A、B、B、A 輪替。這台電腦多人共用，相鄰的兩次量測遇到的忙碌程度最接近，輪內比較才公平。
// 沒有輪到的那一站是閒置的。兩站共用一個 PostgreSQL，各用自己的資料庫。
// --pair 換成別的兩站，old 是另存在 ~/bench-ap49/assetpilot-old 的舊版 Go，用來比較修改前後。--ops 只跑部分重操作。
// 結果逐行寫到 ~/bench-ap49/results/<模式>-<時間>.jsonl，中斷時看得出跑到哪裡。
import assert from 'node:assert/strict';
import { appendFileSync, existsSync, mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { Worker } from 'node:worker_threads';
import { Station, admin, copyDatabase, machine, origin, saved, state } from './lab.mjs';
import { distribution, median } from './metrics.mjs';

const mode = process.argv[2];
const smoke = process.argv.includes('--smoke');
const option = (name) => process.argv.find((a) => a.startsWith(`--${name}=`))?.slice(name.length + 3);
const only = option('only');
const ops = option('ops')?.split(',');
const [first, second] = (option('pair') ?? 'node,go').split(',');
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

// calm 等電腦閒下來才開始，每一輪最多等 5 分鐘，每個項目最多再等 30 秒。其他人的測試常把處理器用滿，那時量到的是搶處理器，不是程式的快慢。
async function calm(limit = 300000) {
  const start = performance.now();
  for (let quiet = 0; quiet < 3 && performance.now() - start < (smoke ? 5000 : limit);) {
    quiet = (await machine(1000)).busyPercent < 35 ? quiet + 1 : 0;
  }
  return Math.round((performance.now() - start) / 1000);
}

async function latency(station, leg, name, clients) {
  const load = await machine(300);
  const ms = [];
  const waves = clients === 1 ? (smoke ? 20 : 60) : (smoke ? 1 : 6);
  for (let i = 0; i < waves; i++) {
    ms.push(...await Promise.all(Array.from({ length: clients }, (_, u) => open(station, name, clients === 1 ? i % 20 : u))));
  }
  report('latency', { ...leg, name, clients, load, loadAfter: await machine(300), ...distribution(ms), ms: ms.map((v) => Math.round(v * 100) / 100) });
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
  const broken = []; // 卡太久時站台會直接斷線，使用者看到的是錯誤頁。等待時間照算到斷線為止
  for (let i = 0; running && i < 2000; i++) {
    const asked = performance.now();
    try { waits.push(await open(station, 'dashboard', 1 + (i % 18))); } catch (err) {
      if (!(err instanceof TypeError)) throw err;
      waits.push(performance.now() - asked);
      broken.push(String(err.cause?.code ?? err.cause ?? err));
    }
    await delay(50);
  }
  const result = await heavyDone;
  await watch;
  assert.equal(result.status, op.status ?? 200, op.name + ' ' + result.status + ' ' + result.text);
  op.check?.(result);
  report('during', { ...leg, name: op.name, load, loadAfter: await machine(300), ms: result.ms, firstByteMs: result.firstByteMs, bytes: result.bytes, idle, waits, broken,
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

const reader = { token: base.users[0], user: 30 };
const own = (id, user) => ({ token: heavy[id], user, ledger: '' });
const json = { 'Content-Type': 'application/json' };
const heavyOperations = [
  { ...csv, ...reader },
  { name: 'xlsx-year', path: '/api/transactions/export?format=xlsx&dateFrom=2026-01-01&dateTo=2026-12-31', ...reader },
  { name: 'performance', path: '/api/stock-performance?market=US&from=2023-12-24&to=2026-12-22', ...own('investor', 31), check: (r) => assert.ok(r.bytes > 10000) },
  { name: 'performance-xlsx', path: '/api/stock-performance?market=US&from=2023-12-24&to=2026-12-22&format=xlsx', ...own('investor', 31) },
  { name: 'import', path: '/api/transactions/import', method: 'POST', body: importBody(), ...own('importer', 32), headers: json,
    check: (r) => assert.equal(JSON.parse(r.text).imported, 10000, r.text) },
  { name: 'backup', path: '/api/database/export', method: 'POST', body: JSON.stringify({ passphrase: 'benchmark-passphrase-0001' }), ...reader, ledger: '',
    headers: json, check: (r) => assert.ok(r.bytes > 1e6) },
  { name: 'bundle-export', path: '/api/account/data-bundle', ...own('heavy', 33), check: (r) => assert.ok(r.bytes > 1e6) },
  { name: 'bundle-restore', path: '/api/account/data-bundle', method: 'POST', ...own('heavy', 33), headers: { 'Content-Type': 'application/zip' },
    check: (r) => assert.equal(JSON.parse(r.text).perTable.transactions.inserted, 100000, r.text),
    async before(database) {
      const client = await admin(database);
      await client.query("DELETE FROM transactions WHERE user_id='heavy'");
      // 發票配對的查詢計畫會隨統計資訊改變，固定成剛整理過的狀態，每一輪才量到同一種情況。
      await client.query('VACUUM ANALYZE transactions');
      await client.end();
    } },
];

// 兩站還原同一個檔案。Node 匯出的 ZIP 不壓縮，10 萬筆交易約 53 MB，超過 Next.js 預設只收 10 MB 的限制，
// Node 沒辦法還原自己匯出的檔案，所以都用 Go 匯出、內容相同但有壓縮的檔案（約 2.5 MB）。
const bundleFile = join(state, 'bundle.zip');
if (mode === 'heavy' && !existsSync(bundleFile)) {
  await copyDatabase('run_bundle', 'bench_heavy');
  const station = new Station('go');
  try {
    await station.start('run_bundle', { token: base.users[0] });
    const { status, content } = await send(station, { path: '/api/account/data-bundle', token: heavy.heavy, user: 33, ledger: '', keep: true });
    assert.equal(status, 200);
    writeFileSync(bundleFile, content);
  } finally { station.stop(); }
}

heavyOperations.at(-1).bodyFile = bundleFile;

const items = mode === 'core'
  ? [...Object.keys(paths).flatMap((name) => [1, 20].map((clients) => (station, leg) => latency(station, leg, name, clients))),
    ...Array.from({ length: smoke ? 1 : 3 }, () => (station, leg) => during(station, leg, { ...csv, ...reader }))]
  : heavyOperations.filter((op) => !ops || ops.includes(op.name)).map((op) => async (station, leg) => {
    await op.before?.(station.database);
    await during(station, leg, op);
  });
const pair = [first, second].filter((k) => !only || k === only);
report('begin', { mode, pair, rounds: smoke ? 1 : 4, fixture: base.fixture, total: base.total, node: process.version });
let stations = [];
try {
  for (let round = 1; round <= (smoke ? 1 : 4); round++) {
    const order = round % 4 === 1 || round % 4 === 0 ? pair : pair.toReversed();
    const waitedSeconds = await calm();
    stations = order.map((kind) => new Station(kind));
    for (const station of stations) {
      station.database = 'run_' + station.kind;
      await copyDatabase(station.database, 'bench_' + mode);
    }
    for (const station of stations) {
      const load = await machine();
      const started = await station.start(station.database, { token: base.users[0] });
      await delay(3000);
      report('start', { kind: station.kind, round, waitedSeconds, load, ...started, idle: station.memory() });
    }
    for (const station of stations) for (let i = 0; i < 5; i++) for (const name of Object.keys(paths)) await open(station, name, i);
    for (const [i, item] of items.entries()) {
      await calm(30000);
      for (const station of i % 2 ? stations.toReversed() : stations) await item(station, { kind: station.kind, round });
    }
    await delay(3000);
    for (const station of stations) {
      report('after', { kind: station.kind, round, memory: station.memory(), errors: station.logs().split('\n').filter((l) => /"level":"ERROR"|Error:/.test(l)).slice(0, 5) });
      station.stop();
    }
  }
} catch (err) {
  report('failed', { message: String(err.stack), cause: String(err.cause ?? ''), logs: stations.map((s) => s.kind + '\n' + s.logs().slice(-2000)) });
  process.exitCode = 1;
  for (const station of stations) station.stop();
}
report('complete', { output });
process.exit();
