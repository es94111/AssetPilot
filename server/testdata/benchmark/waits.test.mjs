import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { EventEmitter } from 'node:events';
import { existsSync, mkdtempDisposableSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { Worker } from 'node:worker_threads';
import { compareWaits } from './wait-summary.mjs';
import { measureWaits, requestTimes, trackWaits } from './waits.mjs';

const statement = { sql: 'SELECT * FROM transactions WHERE user_id = $1', params: ['fixture-private'] };

test('measure only matching synchronous PostgreSQL round trips, including already delivered results', () => {
  let clock = 0;
  const worker = { postMessage() { clock += 3; } };
  const atomics = { wait(view) {
    if (view[0]) return 'not-equal';
    clock += 7;
    view[0] = 1;
    view[1] = 6;
    return 'ok';
  } };
  const post = worker.postMessage, wait = atomics.wait;
  const finish = trackWaits(worker, atomics, () => clock);
  const shared = new SharedArrayBuffer(16);
  const state = new Int32Array(shared, 0, 2);
  worker.postMessage({ ...statement, shared });
  assert.equal(atomics.wait(state, 0, 0), 'ok');
  worker.postMessage({ ...statement, sql: 'SELECT 1', shared });
  assert.equal(atomics.wait(state, 0, 0), 'not-equal');
  worker.postMessage({ unrelated: true });
  atomics.wait(new Int32Array(new SharedArrayBuffer(8)), 0, 0);
  const report = finish();
  assert.deepEqual(report, { reads: 1, readUs: 10, other: 1, otherUs: 3, firstWorkers: 1, firstBuffers: 1, maxReplyBytes: 6 });
  assert.equal(worker.postMessage, post);
  assert.equal(atomics.wait, wait);
  assert.doesNotMatch(JSON.stringify(report), /private|SELECT|params|user/);
});

test('count identities across requests and read only the shared reply length', () => {
  const proto = { postMessage() {} };
  const ops = { wait() { return 'not-equal'; } };
  const worker = Object.create(proto);
  const shared = new SharedArrayBuffer(24);
  function measure(sender, buffer, length) {
    const finish = trackWaits(proto, ops);
    const state = new Int32Array(buffer, 0, 2);
    state.set([1, length]);
    sender.postMessage({ ...statement, shared: buffer });
    ops.wait(state, 0, 0);
    const { firstWorkers, firstBuffers, maxReplyBytes } = finish();
    return [firstWorkers, firstBuffers, maxReplyBytes];
  }
  assert.deepEqual(measure(worker, shared, 16), [1, 1, 16]);
  assert.deepEqual(measure(worker, shared, 5), [0, 0, 5]);
  assert.deepEqual(measure(Object.create(proto), shared, 1), [1, 0, 1]);
  assert.deepEqual(measure(worker, new SharedArrayBuffer(12), 4), [0, 1, 4]);
  for (const length of [0, -1, 17]) assert.throws(() => measure(worker, shared, length), /Incomplete/);
});

test('restore the original functions and reject missed, overlapping or timed-out replies', () => {
  for (const issue of ['missing', 'overlap', 'timed-out', 'wrong-buffer']) {
    const worker = { postMessage() {} };
    const atomics = { wait() { return issue === 'timed-out' ? 'timed-out' : 'ok'; } };
    const post = worker.postMessage, wait = atomics.wait;
    const finish = trackWaits(worker, atomics);
    const shared = new SharedArrayBuffer(16);
    worker.postMessage({ ...statement, shared });
    if (issue === 'overlap') worker.postMessage({ ...statement, shared });
    if (issue !== 'missing') {
      const state = new Int32Array(issue === 'wrong-buffer' ? new SharedArrayBuffer(16) : shared);
      state[0] = 1;
      state[1] = 1;
      atomics.wait(state, 0, 0);
    }
    assert.throws(finish, /Incomplete/);
    assert.equal(worker.postMessage, post);
    assert.equal(atomics.wait, wait);
  }
});

test('accept only numeric request totals that fit inside the HTTP measurement', () => {
  const row = { reads: 2, readUs: 321, other: 3, otherUs: 83, firstWorkers: 1, firstBuffers: 1, maxReplyBytes: 42 };
  assert.deepEqual(requestTimes(480, row), { ...row, httpUs: 480 });
  for (const value of [{ ...row, firstBuffers: 6 }, { ...row, firstWorkers: -1 },
    { ...row, maxReplyBytes: 0 }, { ...row, maxReplyBytes: 64 * 1024 * 1024 + 1 },
    null, { ...row, reads: 0 }, { ...row, sql: 'private' },
    { ...row, otherUs: 200 }, { ...row, other: 0 }, { ...row, reads: 1.5 },
    { ...row, readUs: -1 }, { ...row, otherUs: Infinity }]) {
    assert.throws(() => requestTimes(480, value));
  }
  for (const time of [0, 403, NaN, '480']) assert.throws(() => requestTimes(time, row));
});

test('bracket each single-user request independently and reject unexpected IPC', async () => {
  const child = new EventEmitter();
  const log = [];
  const counters = { reads: 2, readUs: 321, other: 3, otherUs: 83, firstWorkers: 1, firstBuffers: 1, maxReplyBytes: 42 };
  const args = { child, measure: async () => { log.push('request'); return 0.4802; } };
  child.send = (command) => {
    log.push(command);
    child.emit('message', command === 'begin-waits' ? 'waits-ready' : counters);
  };
  assert.deepEqual(await measureWaits(args), { ...counters, httpUs: 480 });
  assert.deepEqual(log, ['begin-waits', 'request', 'end-waits']);
  child.send = () => child.emit('message', 'failed');
  await assert.rejects(measureWaits(args), /not ready/);
});

const fixture = { event: 'fixture', mode: '--latency', total: 100000, users: 20 };
const names = ['dashboard', 'transactions', 'reports'];

function runs(offset) {
  const workerSha256 = offset === 0
    ? 'f03c04c8cccbbc39c29c65e8d809fd1cf23a30fad1d78357afd6d4bc47b24415'
    : '63264bbe41999ef1475432f134df4fc9eb78c5516b06f4156a6dad2aa7ec69a4';
  return [0, 1, 2].map((n) => [
    { ...fixture, mode: '--waits', workerSha256 },
    { event: 'ready', startupMs: 1, idleRssKiB: 2 },
    ...names.map((name) => ({ event: 'warmup', name, ms: 1 })),
    ...names.map((name) => ({ event: 'waits', name, requests: Array.from({ length: 40 }, (_, i) => ({
      reads: 1, readUs: [1, 10, 10, 100][i % 4], other: 1, otherUs: [100, 10, 10, 1][i % 4],
      firstWorkers: name === 'dashboard' && !i ? 1 : 0, firstBuffers: name === 'dashboard' && !i ? 1 : 0,
      maxReplyBytes: 10 + i + n,
      httpUs: [110, 25, 25, 110][i % 4] + offset + n,
    })) })),
    { event: 'complete', mode: '--waits' },
  ]);
}

test('calculate waits and residuals per request before taking within-run and across-run medians', () => {
  const current = runs(50);
  current[1][6].requests[17].firstWorkers = 1;
  current[1][7].requests[3].firstBuffers = 2;
  const report = compareWaits(runs(0), current, fixture);
  // Each batch has 20 waits of 20 us and 20 of 101 us. Median of totals
  // differs from the sum of the medians of the two categories.
  assert.deepEqual(report.routes.dashboard.previous, {
    reads: [1, 1], other: [1, 1], readUs: 10, otherUs: 10,
    workerUs: 60.5, httpUs: 68.5, residualUs: 8,
  });
  assert.equal(report.routes.transactions.current.residualUs, 58);
  assert.deepEqual(report.transport.current, [
    { workers: 1, buffers: 1, maxReplyBytes: 49 },
    { workers: 2, buffers: 3, maxReplyBytes: 50 },
    { workers: 1, buffers: 1, maxReplyBytes: 51 },
  ]);
  assert.equal(report.routes.reports.current.httpUs, 118.5);
});

test('reject copied, malformed, mislabelled or incomplete request batches', () => {
  for (const change of [
    (r) => { r.pop(); },
    (r) => { r[0].pop(); },
    (r) => { r[1][5].requests.pop(); },
    (r) => { r[0][0].mode = '--plans'; },
    (r) => { r[1][0].users--; },
    (r) => { r[1][5].name = 'reports'; },
    (r) => { r[1][6].requests[0].readUs = 200; },
    (r) => { r[0][5].requests[0].firstWorkers = 0; },
    (r) => { r[0][5].requests[0].firstBuffers = 0; },
    (r) => { delete r[2][7].requests[10].maxReplyBytes; },
    (r) => { r[1][6].requests[0].values = 'private'; },
    (r) => { r[0][5].sql = 'private'; },
    (r) => { r[2] = structuredClone(r[1]); r[2][1].startupMs++; r[2][6].requests[3].maxReplyBytes++; },
    (r) => { r[1].splice(5, 3, ...runs(0)[1].slice(5, 8)); },
  ]) {
    const after = runs(50);
    change(after);
    assert.throws(() => compareWaits(runs(0), after, fixture));
  }
});

test('archive six synthetic runs once, replay all samples and reject damaged or incomplete logs', () => {
  using temp = mkdtempDisposableSync(join(tmpdir(), 'mock-waits-'));
  const reference = JSON.parse(readFileSync(new URL('../node-baseline.json', import.meta.url)));
  const paths = [...runs(0), ...runs(50)].map((events, index) => {
    events[0] = { ...reference.summary.fixture, mode: '--waits', workerSha256: events[0].workerSha256 };
    const path = join(temp.path, index + '.log');
    writeFileSync(path, events.map((r) => JSON.stringify(r)).join('\n') + '\n');
    return path;
  });
  const output = join(temp.path, 'synthetic.json');
  const cli = (...args) => spawnSync(process.execPath, [join(import.meta.dirname, 'wait-summary.mjs'), ...args],
    { encoding: 'utf8' });
  const first = cli('--save', output, ...paths);
  assert.equal(first.status, 0, first.stderr);
  assert.equal(JSON.parse(first.stdout).routes.reports.current.httpUs, 118.5);
  const replay = cli('--replay', output);
  assert.equal(replay.status, 0);
  assert.equal(replay.stdout, first.stdout);
  const saved = readFileSync(output, 'utf8');
  assert.equal(cli('--save', output, ...paths).status, 1);
  assert.equal(readFileSync(output, 'utf8'), saved);
  const damaged = JSON.parse(saved);
  damaged.current[0][5].requests[0].httpUs++;
  writeFileSync(output, JSON.stringify(damaged));
  assert.equal(cli('--replay', output).status, 1);
  const missing = join(temp.path, 'missing.json');
  writeFileSync(paths[1], '{"event":"fixture","extra":"fixture-private"}\n');
  const failed = cli('--save', missing, ...paths);
  assert.equal(failed.status, 1);
  assert.doesNotMatch(failed.stderr + failed.stdout, /fixture-private/);
  assert.equal(existsSync(missing), false);
});

test('the two builds cannot be reversed, even with the same transaction fixture and Node version', () => {
  assert.throws(() => compareWaits(runs(50), runs(0), fixture));
});

test('a failed HTTP request still ends timing and preserves the original failure', async () => {
  const child = new EventEmitter();
  const commands = [];
  child.send = (command) => {
    commands.push(command);
    child.emit('message', command === 'begin-waits' ? 'waits-ready' : 'waits-failed');
  };
  const measure = async () => { throw new Error('HTTP response rejected'); };
  await assert.rejects(measureWaits({ child, measure }), /HTTP response rejected/);
  assert.deepEqual(commands, ['begin-waits', 'end-waits']);
});

test('observe a real worker reply via shared memory without reading the result', async () => {
  const worker = new Worker(`
    const { parentPort } = require('node:worker_threads');
    parentPort.once('message', ({ shared }) => {
      const state = new Int32Array(shared);
      state[1] = 7;
      Atomics.store(state, 0, 1);
      Atomics.notify(state, 0);
    });
  `, { eval: true });
  const ops = { wait: Atomics.wait };
  const finish = trackWaits(worker, ops);
  try {
    const shared = new SharedArrayBuffer(16);
    const state = new Int32Array(shared);
    worker.postMessage({ ...statement, shared });
    assert.notEqual(ops.wait(state, 0, 0, 10000), 'timed-out');
    assert.equal(state[1], 7);
    const counters = finish();
    assert.equal(counters.reads, 1);
    assert.equal(counters.maxReplyBytes, 7);
    assert.ok(counters.readUs > 0);
    assert.equal(counters.other, 0);
  } finally {
    await worker.terminate();
  }
});
