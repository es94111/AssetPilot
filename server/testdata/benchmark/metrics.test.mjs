import assert from 'node:assert/strict';
import test from 'node:test';
import { summarize, summarizeSoak } from './summary.mjs';
import { checkFixture } from './fixture.mjs';
import { acrossRuns, distribution, median, memorySample, sample } from './metrics.mjs';

test('diagnostics require both heaps and keep only numeric memory counters', () => {
  const usage = { heapUsed: 1024, external: 0, arrayBuffers: 0 };
  const readings = { before: usage, after: usage };
  const data = { main: readings, worker: readings, rssBefore: 100000, rssAfter: 90000 };
  const reply = { type: 'memory-sample', ...data };
  assert.deepEqual(memorySample(reply), data);
  for (const invalid of [
    { ...reply, type: 'soak' }, { ...reply, worker: undefined }, { ...reply, rssBefore: -1 },
    { ...reply, main: { ...readings, before: { ...usage, heapUsed: '42' } } },
    { ...reply, worker: { ...readings, after: { ...usage, external: -1 } } },
    { ...reply, main: { ...readings, before: { ...usage, diagnostic: 'private' } } },
  ]) assert.throws(() => memorySample(invalid));
});

test('median includes both central samples and p95 uses nearest rank', () => {
  const values = Array.from({ length: 20 }, (_, i) => 20 - i);
  assert.deepEqual(distribution(values), { count: 20, median: 10.5, p95: 19 });
  assert.equal(values[0], 20);
  assert.throws(() => distribution(values.slice(1)));
  for (const invalid of [[], [-1], [NaN], [Infinity]]) assert.throws(() => median(invalid));
});

test('compare the median of three runs, without pooling or dropping measurements', () => {
  const run = (ms) => Array(20).fill(ms);
  assert.deepEqual(acrossRuns([run(80), run(20), run(3000)]), { median: 80, p95: 80 });
  assert.throws(() => acrossRuns([run(1), run(2)]));
  assert.throws(() => acrossRuns([run(1), run(1), [...run(1), 1]]));
});

test('exact concurrency and no retries on a failed response', async () => {
  for (const n of [1, 20]) {
    const users = Array.from({ length: n }, (_, i) => 'client-' + i);
    const seen = new Set();
    let active = 0;
    let peak = 0;
    const values = await sample(users, 40, async (user) => {
      seen.add(user);
      peak = Math.max(peak, ++active);
      await Promise.resolve();
      active--;
      return 3;
    });
    assert.equal(values.length, 40);
    assert.equal(peak, n);
    assert.equal(seen.size, n);
  }
  let calls = 0;
  await assert.rejects(sample(['one'], 20, async () => { calls++; throw new Error('HTTP error'); }), /HTTP/);
  assert.equal(calls, 1);
  await assert.rejects(sample([], 20, async () => 1));
});

test('fixture access is limited to the temporary loopback test database', () => {
  const env = { HOME: '/tmp/bench-abc123', ENV_PATH: '/tmp/bench-abc123/.env',
    DATABASE_URL: 'postgresql://postgres:' + 'a'.repeat(48) + '@127.0.0.1:55000/assetpilot_bench_test' };
  assert.doesNotThrow(() => checkFixture(env));
  for (const override of [
    { HOME: '/tmp' }, { ENV_PATH: '.env' }, { DIRECT_URL: env.DATABASE_URL },
    { DATABASE_URL: env.DATABASE_URL.replace('127.0.0.1', 'example.test') },
    { DATABASE_URL: env.DATABASE_URL.replace('assetpilot_bench_test', 'original') },
    { DATABASE_URL: env.DATABASE_URL + '?host=example.test' },
  ]) assert.throws(() => checkFixture({ ...env, ...override }), /loopback/);
});

test('a summary requires three finished runs on one platform with the same synthetic data', () => {
  const run = (ms) => [
    { event: 'fixture', mode: '--latency', fixture: 'ab'.repeat(32), total: 100000, users: 20,
      november: 4095140, platform: 'test', arch: 'arm64', node: 'test' },
    { event: 'ready', startupMs: ms, idleRssKiB: 1000 },
    ...['dashboard', 'transactions', 'reports'].map(name => ({ event: 'warmup', name, ms })),
    ...['dashboard', 'transactions', 'reports'].flatMap(name => [1, 20].map(clients => ({
      event: 'latency', name, clients, ms: Array(40).fill(ms), count: 40, median: ms, p95: ms,
    }))),
    { event: 'overlap', csvMs: 1200, dashboardMs: 890, offset: 25 },
    { event: 'complete', mode: '--latency' },
  ];
  const runs = [run(30),run(10),run(20)];
  assert.equal(summarize(runs).latency.dashboard[20].p95, 20);
  assert.throws(() => summarize(runs.slice(1)));
  assert.throws(() => summarize([run(10), run(20), run(30).slice(0, -1)]));
  for (const field of ['node', 'fixture', 'platform']) {
    const bad = run(30);
    bad[0][field] = 'different';
    assert.throws(() => summarize([run(10), run(20), bad]));
  }
  runs[0].find((e) => e.event === 'latency').ms.pop();
  assert.throws(() => summarize(runs));
});

test('long-running measurements require every minute over two hours without gaps', () => {
  const samples = Array.from({ length: 121 }, (_, minute) => ({
    minute, elapsedMs: minute * 60000 + 800, rssKiB: 4096 + minute, connections: 2,
    timings: { dashboard: 550, reports: 150, transactions: 100 },
  }));
  assert.equal(summarizeSoak(samples).rssKiB.length, 6);
  assert.deepEqual(summarizeSoak(samples).connections, [2, 2, 2, 2, 2, 2]);
  assert.throws(() => summarizeSoak(samples.slice(1)));
  for (const override of [{ minute: 10 }, { elapsedMs: 0 }, { elapsedMs: 120999 }, { connections: -1 }, { timings: {} }]) {
    const invalid = samples.with(1, { ...samples[1], ...override });
    assert.throws(() => summarizeSoak(invalid));
  }
});
