// Internal child of local.mjs. Only use synthetic users on a loopback server.
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { once } from 'node:events';
import { createServer } from 'node:net';
import { setTimeout as delay } from 'node:timers/promises';
import pg from 'pg';
import { setup } from './fixture.mjs';
import { sample, distribution, diagnoseMemory, probeOptions, readLive } from './metrics.mjs';

const mode = process.argv[2];
const paths = {
  dashboard: '/api/dashboard?yearMonth=2026-11',
  transactions: '/api/transactions?page=1&limit=15',
  reports: '/api/reports?type=expense&from=2026-11-01&to=2026-11-30',
  csv: '/api/transactions/export?format=csv',
};
const report = (event, fields) => console.log(JSON.stringify({ event, ...fields }));
const { users, fixture, total, november } = await setup();
const metadata = { fixture, total, november, users: users.length, mode, platform: process.platform, arch: process.arch, node: process.version };
if (mode === '--waits') {
  const { createHash } = await import('node:crypto');
  const { readFileSync } = await import('node:fs');
  metadata.workerSha256 = createHash('sha256').update(readFileSync('lib/pgSyncWorker.cjs')).digest('hex');
}
report('fixture', metadata);
const socket = createServer();
socket.listen(0, '127.0.0.1');
await once(socket, 'listening');
const port = socket.address().port;
await new Promise((resolve) => socket.close(resolve));
const origin = 'http://127.0.0.1:' + port;

async function measure(name, token) {
  const start = performance.now();
  const res = await fetch(origin + paths[name], {
    headers: { Cookie: 'authToken=' + token, 'X-Ledger-Id': 'benchmark' },
    redirect: 'error', signal: AbortSignal.timeout(180000),
  });
  const bytes = await res.arrayBuffer();
  const ms = performance.now() - start;
  assert.equal(res.status, 200, name + ' HTTP ' + res.status);
  const type = res.headers.get('content-type');
  const body = new TextDecoder().decode(bytes);
  if (name === 'csv') {
    assert.match(type, /^text\/csv/);
    assert.equal(body.trimEnd().split('\n').length, total + 1);
  } else {
    assert.match(type, /^application\/json/);
    const data = JSON.parse(body);
    if (name === 'transactions') {
      assert.equal(data.total, total);
      assert.equal(data.pageSize, 15);
      assert.equal(data.items.length, 15);
    } else if (name === 'dashboard') {
      assert.equal(data.yearMonth, '2026-11');
      assert.equal(data.expense, november);
    } else assert.equal(data.total, november);
  }
  return ms;
}

const start = performance.now();
const observe = mode === '--observe' || mode === '--observe-smoke';
const plans = mode === '--plans';
const waits = mode === '--waits';
const probe = probeOptions(mode);
const child = spawn(process.execPath, ['--import', './server/testdata/benchmark/offline.mjs',
  ...(observe ? ['--import', './server/testdata/benchmark/memory-probe.mjs?live'] : []),
  ...(plans ? ['--import', './server/testdata/benchmark/plan-probe.mjs'] : []),
  ...(waits ? ['--import', './server/testdata/benchmark/wait-probe.mjs'] : []),
  ...probe,
  'node_modules/next/dist/bin/next', 'start', '--hostname', '127.0.0.1', '--port', String(port)], {
  stdio: probe.length || observe || plans || waits ? ['ignore', 'ignore', 'ignore', 'ipc'] : 'ignore', env: { ...process.env, PORT: String(port) },
});

function rssKiB() {
  const rss = Number(execFileSync('ps', ['-o', 'rss=', '-p', String(child.pid)], { encoding: 'utf8' }).trim());
  assert.ok(Number.isSafeInteger(rss) && rss > 0);
  return rss;
}

try {
  for (;;) {
    if (child.exitCode !== null || child.signalCode || performance.now() - start > 60000) throw new Error('Next.js did not become ready');
    try {
      const res = await fetch(origin + '/api/health', { signal: AbortSignal.timeout(2000), redirect: 'error' });
      if (res.ok && (await res.json()).status === 'ok') break;
    } catch { /* process is starting */ }
    await delay(50);
  }
  const startupMs = performance.now() - start;
  await delay(3000);
  report('ready', { startupMs, idleRssKiB: rssKiB() });
  for (const name of ['dashboard', 'transactions', 'reports']) {
    report('warmup', { name, ms: await measure(name, users[0]) });
  }
  if (mode === '--soak' || observe) await soak();
  else if (plans) {
    const { diagnosePlans } = await import('./plans.mjs');
    await diagnosePlans({ child, measure: (name) => measure(name, users[0]), report });
  } else if (waits) {
    const { measureWaits } = await import('./waits.mjs');
    for (const name of ['dashboard', 'transactions', 'reports']) {
      const requests = [];
      for (let i = 0; i < 40; i++) {
        requests.push(await measureWaits({ child, measure: () => measure(name, users[0]) }));
      }
      report('waits', { name, requests });
    }
  } else if (probe.length) {
    await diagnoseMemory({ mode: mode === '--heap-no-opt' ? '--heap' : mode, users, measure, child, report });
  } else {
    if (mode === '--latency') {
      for (const name of ['dashboard', 'transactions', 'reports']) {
        for (const n of [1, 20]) {
          const ms = await sample(users.slice(0, n), 40, (token) => measure(name, token));
          report('latency', { name, clients: n, ms, ...distribution(ms) });
        }
      }
    }
    // Confirm the second user really started before the export finished.
    const begin = performance.now();
    const csv = measure('csv', users[0]);
    await delay(25);
    const offset = performance.now() - begin;
    const [csvMs, dashboardMs] = await Promise.all([csv, measure('dashboard', users[1])]);
    assert.ok(offset < csvMs, 'Export ended before the dashboard request');
    report('overlap', { csvMs, dashboardMs, offset });
  }
  report('complete', { mode });
} finally {
  if (child.exitCode === null && child.signalCode === null) {
    const done = once(child, 'close');
    child.kill('SIGTERM');
    await done;
  }
}

async function soak() {
  const check = new pg.Client({ connectionString: process.env.DATABASE_URL });
  await check.connect();
  try {
    const start = performance.now();
    const interval = 60000;
    const last = mode === '--observe-smoke' ? 1 : 120;
    for (let minute = 0; minute <= last; minute++) {
      const due = start + minute * interval;
      while (performance.now() < due) await delay(Math.ceil(due - performance.now()));
      if (performance.now() - due > interval / 2) throw new Error('Missed a sampling window');
      const timings = {};
      for (const name of ['dashboard', 'transactions', 'reports']) {
        timings[name] = await measure(name, users[minute % users.length]);
      }
      const { rows } = await check.query(`SELECT count(*)::int AS n FROM pg_stat_activity
        WHERE datname=current_database() AND pid<>pg_backend_pid() AND backend_type='client backend'`);
      const reading = { minute, elapsedMs: performance.now() - start, rssKiB: rssKiB(), connections: rows[0].n, timings };
      if (!observe) {
        report('soak', reading);
        continue;
      }
      // Independent control only. No --expose-gc, no forced collection, no extra HTTP requests.
      const after = await readLive(child);
      const sampled = performance.now();
      if (sampled - start - reading.elapsedMs > 2000) throw new Error('Late heap observation');
      report('observe', { ...reading, after });
      if (minute === last) continue;
      await delay(30000);
      const idle = await readLive(child);
      const gapMs = performance.now() - sampled;
      if (gapMs < 29000 || gapMs > 35000 || performance.now() >= due + interval) {
        throw new Error('Missed idle observation');
      }
      report('idle', { minute, gapMs, idle });
    }
  } finally {
    await check.end();
  }
}
