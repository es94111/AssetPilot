import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdtempDisposableSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import * as metrics from './metrics.mjs';

test('only the isolated optimizer control changes V8 flags and its preload', () => {
  for (const mode of ['--smoke', '--latency', '--soak', '--observe', '--observe-smoke']) {
    assert.deepEqual(metrics.probeOptions(mode), []);
  }
  for (const mode of ['--heap', '--spaces', '--memory']) {
    assert.deepEqual(metrics.probeOptions(mode), ['--expose-gc', '--import', './server/testdata/benchmark/memory-probe.mjs']);
  }
  assert.deepEqual(metrics.probeOptions('--heap-no-opt'), [
    '--no-maglev', '--no-turbofan', '--expose-gc', '--import', './server/testdata/benchmark/memory-probe.mjs?no-opt',
  ]);
});

test('heap diagnostics require complete numeric counters from both threads', () => {
  const heap = { heapUsed: 1000, heapPhysical: 1600, oldSpace: 650, largeObjectSpace: 100,
    codeSpace: 120, codeAndMetadata: 150, bytecodeAndMetadata: 90 };
  const body = { main: heap, worker: heap, rssAfter: 4000 };
  const reply = { type: 'heap-sample', ...body };
  assert.deepEqual(metrics.heapSample(reply), body);
  for (const invalid of [
    { ...reply, type: 'memory-sample' }, { ...reply, worker: null }, { ...reply, rssAfter: 0 },
    { ...reply, main: { ...heap, oldSpace: '650' } },
    { ...reply, worker: { ...heap, codeSpace: -1 } },
    { ...reply, main: { ...heap, additional: 'private' } },
    { ...reply, worker: { ...heap, largeObjectSpace: undefined } },
  ]) assert.throws(() => metrics.heapSample(invalid), /Invalid heap counters/);
  assert.throws(() => metrics.memorySample(reply), /Invalid memory counters/);
});

test('space samples separate capacity from live bytes and reject mixed modes', () => {
  const counters = { heapUsed: 200, heapPhysical: 800, newUsed: 0, newPhysical: 512,
    oldUsed: 100, oldPhysical: 120, largeUsed: 0, largePhysical: 0, codePhysical: 60 };
  const sample = { main: counters, worker: counters, rssAfter: 2000 };
  const reply = { type: 'spaces-sample', ...sample };
  assert.deepEqual(metrics.spaceSample(reply), sample);
  for (const invalid of [{ ...reply, type: 'heap-sample' }, { ...reply, worker: null },
    { ...reply, main: { ...counters, newPhysical: -1 } }, { ...reply, worker: { ...counters, oldPhysical: 0.5 } },
    { ...reply, worker: { ...counters, extra: 'private' } }, { ...reply, rssAfter: 0 },
  ]) assert.throws(() => metrics.spaceSample(invalid), /Invalid spaces/);
  assert.throws(() => metrics.heapSample(reply));
  assert.throws(() => metrics.memorySample(reply));
});

test('probe locates a retained array in the worker and keeps memory diagnostics separate', () => exerciseProbe('--heap'));
test('the optimizer control collects both heaps on the same schedule', () => exerciseProbe('--heap-no-opt'));

async function exerciseProbe(variant) {
  // Run the same preload on a child and a worker. No database connection or server is needed.
  using home = mkdtempDisposableSync(join(tmpdir(), 'bench-'));
  // Match the real server's file-backed worker so Node runs its --import preload.
  writeFileSync(join(home.path, 'worker.cjs'), `
    const { parentPort } = require('node:worker_threads');
    parentPort.on('message', (retain) => {
      globalThis.items = retain ? Array(524288).fill(42) : null;
      parentPort.postMessage('ready');
    });
    parentPort.postMessage('ready');
  `);
  const main = join(home.path, 'main.cjs');
  writeFileSync(main, `
    const { Worker } = require('node:worker_threads');
    const w = new Worker(require.resolve('./worker.cjs'), { workerData: { pgPoolConfig: {} } });
    w.on('message', m => process.send(m));
    process.on('message', m => { if (typeof m === 'boolean') w.postMessage(m); });
  `);
  const args = metrics.probeOptions(variant);
  args[args.length - 1] = new URL(args.at(-1), new URL('../../../', import.meta.url)).href;
  const child = spawn(process.execPath, [...args, main], {
    env: { HOME: home.path, ENV_PATH: join(home.path, '.env'),
      DATABASE_URL: 'postgresql://postgres:' + 'a'.repeat(48) + '@127.0.0.1:55000/assetpilot_bench_test' },
    stdio: ['ignore', 'ignore', 'inherit', 'ipc'],
  });
  const closed = once(child, 'close');
  const signal = AbortSignal.timeout(10000);
  async function exchange(message) {
    const result = once(child, 'message', { signal });
    if (message !== undefined) child.send(message);
    return (await result)[0];
  }
  const read = async () => metrics.heapSample(await exchange('sample-heap'));
  try {
    assert.equal(await exchange(), 'ready');
    const before = await read();
    assert.equal(await exchange(true), 'ready');
    const held = await read();
    assert.equal(await exchange(false), 'ready');
    const released = await read();
    // More than 1 MiB even with pointer compression. Leave room for unrelated allocations.
    assert.ok(held.worker.largeObjectSpace - before.worker.largeObjectSpace > 1024 * 1024);
    assert.ok(held.worker.largeObjectSpace - released.worker.largeObjectSpace > 1024 * 1024);
    assert.ok(Math.abs(held.main.largeObjectSpace - before.main.largeObjectSpace) < 1024 * 1024);
    const legacy = metrics.memorySample(await exchange('sample-memory'));
    assert.ok(legacy.main.after.heapUsed > 0 && legacy.worker.after.heapUsed > 0);
    const users = Array.from({ length: 20 }, (_, i) => i);
    const routes = ['dashboard', 'transactions', 'reports'];
    for (const mode of ['--heap', '--memory', '--spaces']) {
      let requests = 0;
      const steps = [];
      await metrics.diagnoseMemory({ mode, users, child,
        measure: async (name, member) => {
          assert.equal(name, routes[requests % 3]);
          assert.equal(member, Math.floor(requests / 3) % 20);
          requests++;
          // Include readiness and the three warmups in the 600-request window.
          assert.ok(requests + 4 <= 600, "diagnostic exceeds the local API request budget");
        },
        report: (event, row) => {
          assert.equal(event, mode.slice(2));
          assert.equal(requests, (row.step + 1) * 3);
          assert.ok(row.rssAfter > 0);
          if (mode === '--heap') assert.ok(row.worker.oldSpace > 0 && row.main.oldSpace > 0);
          else if (mode === '--spaces') {
            for (const heap of [row.worker, row.main]) {
              assert.ok(heap.newPhysical > 0 && heap.oldPhysical > 0 && heap.oldUsed > 0);
              assert.ok(heap.newPhysical <= heap.heapPhysical);
            }
          } else assert.ok(row.worker.after.heapUsed > 0 && row.main.after.heapUsed > 0);
          steps.push(row.step);
        },
      });
      const extended = mode === '--spaces';
      assert.equal(requests, extended ? 543 : 363);
      assert.deepEqual(steps, Array.from({ length: extended ? 10 : 7 }, (_, i) => i * 20));
    }
    await assert.rejects(metrics.diagnoseMemory({ mode: '--soak', users, child }), /diagnostic mode/);
    await assert.rejects(metrics.diagnoseMemory({ mode: '--heap', users, child,
      measure: async () => { throw new Error('HTTP error'); },
    }), /HTTP error/);
  } finally {
    child.kill('SIGTERM');
    await closed;
  }
}
