import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { isDeepStrictEqual } from 'node:util';
import { median } from './metrics.mjs';
import { checkStart, readEvents } from './summary.mjs';
import { requestTimes } from './waits.mjs';

const names = ['dashboard', 'transactions', 'reports'];

// lib/pgSyncWorker.cjs in the two latency references, in order. The
// fixture and Node version are deliberately identical across these builds.
const workers = [
  'f03c04c8cccbbc39c29c65e8d809fd1cf23a30fad1d78357afd6d4bc47b24415', // d60ad41d
  '63264bbe41999ef1475432f134df4fc9eb78c5516b06f4156a6dad2aa7ec69a4', // fa7d3099
];

function route(batches) {
  const range = (key) => {
    const values = batches.flat().map((r) => r[key]);
    return [Math.min(...values), Math.max(...values)];
  };
  const middle = (read) => median(batches.map((rows) => median(rows.map(read))));
  return {
    reads: range('reads'), other: range('other'),
    readUs: middle((r) => r.readUs), otherUs: middle((r) => r.otherUs),
    workerUs: middle((r) => r.readUs + r.otherUs), httpUs: middle((r) => r.httpUs),
    residualUs: middle((r) => r.httpUs - r.readUs - r.otherUs),
  };
}

export function compareWaits(previous, current, fixture) {
  if (previous.length !== 3 || current.length !== 3) throw new Error('Expected three runs per build');
  const seen = new Set();
  const batches = [...previous, ...current].map((run, index) => {
    const workerSha256 = workers[index < 3 ? 0 : 1];
    const first = checkStart(run, { ...fixture, mode: '--waits', workerSha256 });
    if (run.length !== first + names.length + 1 ||
        !isDeepStrictEqual(run.at(-1), { event: 'complete', mode: '--waits' })) throw new Error('Incomplete run');
    const rows = names.map((name, i) => {
      const row = run[first + i];
      if (row?.event !== 'waits' || row.name !== name || Object.keys(row).length !== 3 ||
          !Array.isArray(row.requests) || row.requests.length !== 40) throw new Error('Invalid request batch');
      return row.requests.map(({ httpUs, ...counters }) => requestTimes(httpUs, counters));
    });
    if (!rows[0][0].firstWorkers || !rows[0][0].firstBuffers) throw new Error('Missing initial worker or buffer');
    // Timing duplicates stay duplicates even when other counters change.
    const series = JSON.stringify(rows.flat().map((r) => [r.httpUs, r.readUs, r.otherUs]));
    if (seen.has(series)) throw new Error('Duplicate worker timings');
    seen.add(series);
    return rows;
  });
  const routes = {};
  for (const [i, name] of names.entries()) {
    const rows = batches.map((batch) => batch[i]);
    routes[name] = { previous: route(rows.slice(0, 3)), current: route(rows.slice(3)) };
  }
  const sha256 = createHash('sha256').update(JSON.stringify({ previous, current })).digest('hex');
  const counts = batches.map((batch) => {
    const requests = batch.flat();
    return {
      workers: requests.reduce((sum, r) => sum + r.firstWorkers, 0),
      buffers: requests.reduce((sum, r) => sum + r.firstBuffers, 0),
      maxReplyBytes: Math.max(...requests.map((r) => r.maxReplyBytes)),
    };
  });
  return { routes, transport: { previous: counts.slice(0, 3), current: counts.slice(3) }, sha256 };
}

const read = (name) => JSON.parse(readFileSync(new URL('../' + name, import.meta.url), 'utf8'));

function archive(previous, current) {
  const old = read('node-baseline.json');
  const updated = read('node-latency-fa7d3099.json');
  if (old.database !== updated.database || !isDeepStrictEqual(old.summary.fixture, updated.summary.fixture)) {
    throw new Error('Different latency references');
  }
  const revisions = [old.revision, updated.revision];
  const summary = compareWaits(previous, current, old.summary.fixture);
  return { revisions, database: old.database, previous, current, summary };
}

export function replayWaits(record) {
  const expected = archive(record.previous, record.current);
  if (!isDeepStrictEqual(record, expected)) throw new Error('Saved worker timings do not match');
  return expected.summary;
}

function save(path, logs) {
  const runs = logs.map(readEvents);
  const record = archive(runs.slice(0, 3), runs.slice(3));
  // One event per line keeps the observation archive readable without
  // expanding each request into a separate indented block.
  const encode = (sets) => '[\n' + sets.map((events) =>
    '    [\n' + events.map((row) => '      ' + JSON.stringify(row)).join(',\n') + '\n    ]').join(',\n') + '\n  ]';
  const { previous, current, summary, ...meta } = record;
  const text = JSON.stringify(meta, null, 2).slice(0, -2) +
    ',\n  "previous": ' + encode(previous) + ',\n  "current": ' + encode(current) +
    ',\n  "summary": ' + JSON.stringify(summary, null, 2).replaceAll('\n', '\n  ') + '\n}\n';
  writeFileSync(path, text, { flag: 'wx', mode: 0o600 });
}

if (import.meta.main) {
  try {
    const [mode, path, ...logs] = process.argv.slice(2);
    if (mode === '--save' && logs.length === 6) save(path, logs);
    else if (mode !== '--replay' || !path || logs.length) throw new Error('Invalid arguments');
    const summary = replayWaits(JSON.parse(readFileSync(path, 'utf8')));
    console.log(JSON.stringify(summary, null, 2));
  } catch {
    console.error('Invalid worker measurements or file error. Use --save <new-file> <six logs> or --replay <file>.');
    process.exitCode = 1;
  }
}
