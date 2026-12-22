// Isolate the PostgreSQL adapter from HTTP and Next.js. These generated
// integer rows exercise the wire format, not application latency or RSS.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { Worker } from 'node:worker_threads';
import { PostgresCompatDatabase } from '../../../lib/postgresRuntime.ts';
import { checkFixture } from './fixture.mjs';
import { trackWaits } from './waits.mjs';

checkFixture(process.env);
const db = new PostgresCompatDatabase();
const select = db.prepare(
  'WITH transactions AS (SELECT generate_series(1, ?::int) AS n) SELECT n FROM transactions ORDER BY n',
);
function read(size) {
  select.bind([size]);
  let n = 0;
  while (select.step()) assert.equal(select.getAsObject().n, ++n);
  assert.equal(n, size);
  select.free();
}

try {
  assert.equal(Math.floor(Number(db.exec('SHOW server_version_num')[0].values[0][0]) / 10000), 17);
  const rows = Array.from({ length: 8220 }, (_, i) => ({ n: i + 1 }));
  const expected = Buffer.byteLength(JSON.stringify({ ok: true, result: { rows, fields: ['n'], rowCount: rows.length } }));
  let queries = 0, maxReplyBytes = 0;
  for (let i = 0; i < 121; i++) {
    const finish = trackWaits(Worker.prototype, Atomics);
    read(rows.length);
    for (let j = 0; j < 13; j++) read(1);
    for (let j = 0; j < 30; j++) db.run('SELECT 1');
    const stats = finish();
    assert.equal(stats.reads, 14);
    assert.equal(stats.other, 30);
    assert.equal(stats.firstWorkers, Number(i === 0));
    assert.equal(stats.firstBuffers, Number(i === 0));
    assert.equal(stats.maxReplyBytes, expected);
    queries += stats.reads + stats.other;
    maxReplyBytes = Math.max(maxReplyBytes, stats.maxReplyBytes);
  }
  // A new worker after close must be distinguishable from a new buffer.
  await db.close();
  const finish = trackWaits(Worker.prototype, Atomics);
  read(2);
  const fresh = finish();
  assert.equal(fresh.firstWorkers, 1);
  assert.equal(fresh.firstBuffers, 0);
  const workerSha256 = createHash('sha256').update(readFileSync('lib/pgSyncWorker.cjs')).digest('hex');
  console.log(JSON.stringify({ event: 'worker-check', workerSha256, queries, maxReplyBytes }));
} finally {
  await db.close();
}
