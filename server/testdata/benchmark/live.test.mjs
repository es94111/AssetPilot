import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdtempDisposableSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { liveSample, readLive, spaceSample } from './metrics.mjs';

test('read both heaps without exposing garbage collection to the server or worker', async () => {
  using home = mkdtempDisposableSync(join(tmpdir(), 'bench-'));
  writeFileSync(join(home.path, 'worker.cjs'), `
    const { parentPort } = require('node:worker_threads');
    if (typeof globalThis.gc === 'function') throw new Error('unexpected GC');
    parentPort.on('message', () => {});
    parentPort.postMessage('ready');
  `);
  const main = join(home.path, 'main.cjs');
  writeFileSync(main, `
    const { Worker } = require('node:worker_threads');
    if (typeof globalThis.gc === 'function') throw new Error('unexpected GC');
    const w = new Worker(require.resolve('./worker.cjs'), { workerData: { pgPoolConfig: {} } });
    w.on('message', m => process.send(m));
  `);
  const child = spawn(process.execPath, ['--import',
    new URL('./memory-probe.mjs?live', import.meta.url).href, main], {
    env: { HOME: home.path, ENV_PATH: join(home.path, '.env'),
      DATABASE_URL: 'postgresql://postgres:' + 'a'.repeat(48) + '@127.0.0.1:55000/assetpilot_bench_test' },
    stdio: ['ignore', 'ignore', 'inherit', 'ipc'],
  });
  const closed = once(child, 'close');
  try {
    const ready = once(child, 'message', { signal: AbortSignal.timeout(10000) });
    assert.equal((await Promise.race([ready, closed]))[0], 'ready');
    for (let i = 0; i < 2; i++) {
      const sample = await readLive(child);
      for (const heap of [sample.main, sample.worker]) {
        assert.ok(heap.heapUsed > 0 && heap.newPhysical > 0 && heap.external > 0);
        assert.ok(heap.arrayBuffers >= 0);
      }
      const reply = { type: 'live-sample', ...sample };
      assert.deepEqual(liveSample(reply), sample);
      assert.throws(() => spaceSample(reply));
      assert.throws(() => liveSample({ ...reply, type: 'spaces-sample' }));
      assert.throws(() => liveSample({ ...reply, worker: { ...reply.worker, external: -1 } }));
      assert.throws(() => liveSample({ ...reply, main: { ...reply.main, extra: 'private' } }));
    }
  } finally {
    child.kill('SIGTERM');
    await closed;
  }
});
