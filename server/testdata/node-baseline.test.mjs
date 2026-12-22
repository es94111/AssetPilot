import assert from 'node:assert/strict';
import test from 'node:test';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { mkdtempDisposableSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { distribution, median } from './benchmark/metrics.mjs';
import { verifySoak } from './verify-soak.mjs';
import { summarize, summarizeMemory, summarizeHeap, summarizeHeapControl, summarizeSpaces } from './benchmark/summary.mjs';

const baseline = JSON.parse(readFileSync(new URL('./node-baseline.json', import.meta.url)));
const memory = JSON.parse(readFileSync(new URL('./node-memory.json', import.meta.url)));

test('Node reference timings are reproducible from all 720 measurements', () => {
  assert.deepEqual(summarize(baseline.runs), baseline.summary);
  assert.equal(createHash('sha256').update(JSON.stringify(baseline.runs)).digest('hex'), baseline.sha256);
  let count = 0;
  for (const event of baseline.runs.flat()) {
    if (event.event !== 'latency') continue;
    const stats = distribution(event.ms);
    count += stats.count;
    for (const key of ['count', 'median', 'p95']) assert.equal(event[key], stats[key]);
  }
  assert.equal(count, 720);
  assert.equal(baseline.image.sizes.length, 3);
  assert.equal(median(baseline.image.sizes), baseline.image.medianBytes);
});

test('the new Node build has its own latency samples for the same workload', () => {
  const record = JSON.parse(readFileSync(new URL('./node-latency-fa7d3099.json', import.meta.url)));
  const { revision, runs } = record;
  assert.equal(revision, 'fa7d3099d4bd0b91e44a1d2a811d6c83c28c3c03');
  const summary = summarize(runs);
  assert.deepEqual(summary.fixture, baseline.summary.fixture);
  const sha256 = createHash('sha256').update(JSON.stringify(runs)).digest('hex');
  assert.deepEqual(record, { revision, database: baseline.database, runs, summary, sha256 });
  const measurements = (run) => run.filter((e) => e.event === 'latency').flatMap((e) => e.ms);
  for (const run of runs) {
    const samples = measurements(run);
    assert.equal(samples.length, 240);
    for (const prior of baseline.runs) assert.notDeepEqual(samples, measurements(prior));
  }
});

test('latency requires independent request samples even with different startups and exports', () => {
  const [a, b, c] = baseline.runs;
  const copied = [...a.slice(0, 5), ...b.slice(5, -2), ...a.slice(-2)];
  assert.throws(() => summarize([copied, b, c]), /Duplicate/);
});

test('latency validates each request batch, warmup and overlapping export in order', () => {
  const [a, b, c] = baseline.runs;
  const times = a[5].ms;
  for (const bad of [
    a.with(1, { ...a[1], idleRssKiB: 0 }),
    a.toSpliced(2, 1),
    a.with(5, { ...a[5], ms: times.with(times.indexOf(Math.min(...times)), 0) }),
    a.with(5, { ...a[5], p95: a[5].p95 + 1 }),
    a.toSpliced(5, 2, a[6], a[5]),
    a.with(-2, { ...a.at(-2), offset: '25' }),
    a.with(-2, { ...a.at(-2), offset: a.at(-2).csvMs }),
    a.with(-2, { ...a.at(-2), dashboardMs: 0 }),
    a.concat({ event: 'unexpected' }),
  ]) assert.throws(() => summarize([bad, b, c]));
});

test('a shared but incomplete or extended fixture is not a valid reference', () => {
  for (const change of [{ platform: undefined }, { november: -1 }, { extra: 'private' }]) {
    const runs = baseline.runs.map((run) => run.with(0, { ...run[0], ...change }));
    assert.throws(() => summarize(runs));
  }
});

test('memory diagnostics reproduce both heap and RSS figures and never replace two-hour samples', () => {
  const { runs, revision, database, ...recorded } = memory;
  assert.equal(revision, baseline.revision);
  assert.equal(database, baseline.database);
  assert.deepEqual(summarizeMemory(runs, baseline.summary.fixture), recorded);
  assert.throws(() => verifySoak(runs), /latency reference/);
});

test('reject incomplete startup, invalid warmups and repeated diagnostic measurements', () => {
  const [a, b, c] = memory.runs;
  for (const bad of [
    a.with(1, { event: 'ready', idleRssKiB: 1000 }),
    a.with(2, { ...a[2], ms: -1 }),
    a.with(3, { ...a[3], event: 'other' }),
    a.with(4, { ...a[4], unexpected: true }),
    a.with(5, { ...a[5], step: 1 }),
    a.with(-1, { event: 'complete', mode: '--soak' }),
    a.slice(0, -2).concat(a.at(-1)),
    // A different startup time does not make copied observations independent.
    b.with(1, a[1]),
  ]) assert.throws(() => summarizeMemory([bad, b, c], baseline.summary.fixture));
});

test('retained memory is attributed to the right heap even when the combined total is unchanged', () => {
  const runs = structuredClone(memory.runs);
  for (const run of runs) {
    run.at(-2).main.after.heapUsed += 1024;
    run.at(-2).worker.after.heapUsed -= 1024;
  }
  const figures = summarizeMemory(runs, baseline.summary.fixture);
  assert.deepEqual(figures.retainedKiB, memory.retainedKiB);
  assert.deepEqual(figures.rssAfterKiB, memory.rssAfterKiB);
  assert.equal(figures.mainKiB.at(-1), memory.mainKiB.at(-1) + 1);
  assert.equal(figures.workerKiB.at(-1), memory.workerKiB.at(-1) - 1);
  // Median of sums can differ from the sum of the two independent medians.
  assert.notEqual(figures.retainedKiB[1], figures.mainKiB[1] + figures.workerKiB[1]);
});

test('the event digest detects changed counters even if none of the medians move', () => {
  const runs = structuredClone(memory.runs);
  runs[0][6].worker.before.external += 1;
  const summary = summarizeMemory(runs, baseline.summary.fixture);
  assert.deepEqual(summary.mainKiB, memory.mainKiB);
  assert.deepEqual(summary.workerKiB, memory.workerKiB);
  assert.deepEqual(summary.retainedKiB, memory.retainedKiB);
  assert.deepEqual(summary.rssAfterKiB, memory.rssAfterKiB);
  assert.notEqual(summary.sha256, memory.sha256);
  for (const events of runs) events.at(-2).rssAfter += 64 * 1024 * 1024;
  const changed = summarizeMemory(runs, baseline.summary.fixture);
  assert.equal(changed.rssAfterKiB.at(-1), memory.rssAfterKiB.at(-1) + 65536);
});

function verifySavedDiagnostic(kind, compute, file = kind) {
  const record = JSON.parse(readFileSync(new URL('./node-' + file + '.json', import.meta.url)));
  const { revision, database } = baseline;
  const { runs } = record;
  const summary = compute(runs, baseline.summary.fixture);
  assert.deepEqual(record, { revision, database, runs, summary });
  assert.equal(summary.sha256, createHash('sha256').update(JSON.stringify(runs)).digest('hex'));
  function verifySeries(series, select) {
    const read = (run, step) => select(run.find((e) => e.event === kind && e.step === step));
    assert.deepEqual(series.change20To120Bytes, runs.map((r) => read(r, 120) - read(r, 20)));
    if (kind === 'spaces') {
      assert.deepEqual(series.change120To180Bytes, runs.map((r) => read(r, 180) - read(r, 120)));
    }
    assert.deepEqual(series.medianKiB, summary.steps.map((step) =>
      Math.round(runs.map((r) => read(r, step)).sort((a, b) => a - b)[1] / 1024)));
  }
  for (const thread of ['main', 'worker']) {
    for (const [field, series] of Object.entries(summary[thread])) {
      verifySeries(series, (row) => row[thread][field]);
    }
  }
  verifySeries(summary.rssAfter, (row) => row.rssAfter);
  assert.throws(() => verifySoak(runs));
  assert.throws(() => summarizeMemory(runs, baseline.summary.fixture));
  return runs;
}

test('recompute both V8 threads and unrounded changes from the saved heap probes', () =>
  verifySavedDiagnostic('heap', summarizeHeap));
test('replay six independent optimizer measurements without reusing the original reference', () => {
  const defaults = verifySavedDiagnostic('heap', summarizeHeap, 'heap-default');
  const controls = verifySavedDiagnostic('heap', summarizeHeapControl, 'heap-no-opt');
  const original = JSON.parse(readFileSync(new URL('./node-heap.json', import.meta.url)));
  // Ignore startup, mode labels and warmup timings when checking for reuse.
  const traces = [...original.runs, ...defaults, ...controls].map((run) => run.filter((e) => e.event === 'heap'));
  for (const [i, trace] of traces.entries()) {
    for (const previous of traces.slice(0, i)) assert.notDeepEqual(trace, previous);
  }
});
test('recompute both intervals from the extended space probes', () =>
  verifySavedDiagnostic('spaces', summarizeSpaces));

// Synthetic counters only. Do not write these runs to a reference file.
function heapRuns(mode = '--heap') {
  return [0, 1, 2].map((index) => {
    const counters = (step) => ({
      heapUsed: (1000 + step + index) * 1024, heapPhysical: 2048 * 1024,
      oldSpace: (600 + step) * 1024, largeObjectSpace: 200 * 1024,
      codeSpace: (100 - index) * 1024, codeAndMetadata: (120 + index) * 1024 + step,
      bytecodeAndMetadata: 8192,
    });
    return [
      { ...baseline.summary.fixture, mode },
      { event: 'ready', startupMs: index + 1, idleRssKiB: 4096 },
      ...['dashboard', 'transactions', 'reports'].map((name) => ({ event: 'warmup', name, ms: 10 })),
      ...[0, 20, 40, 60, 80, 100, 120].map((step) => ({
        event: 'heap', step, main: counters(step), worker: counters(120 - step),
        rssAfter: 8192 * 1024 + index * step,
      })),
      { event: 'complete', mode },
    ];
  });
}

test('the optimizer control cannot substitute for a standard heap probe or a timed observation', () => {
  const runs = heapRuns('--heap-no-opt');
  const fixture = baseline.summary.fixture;
  const report = summarizeHeapControl(runs, fixture);
  assert.deepEqual(report.main.codeAndMetadata.change20To120Bytes, [100, 100, 100]);
  assert.notEqual(report.sha256, summarizeHeap(heapRuns(), fixture).sha256);
  assert.throws(() => summarizeHeap(runs, fixture));
  assert.throws(() => summarizeHeapControl(heapRuns(), fixture));
  assert.throws(() => summarizeHeapControl([runs[0], heapRuns()[1], runs[2]], fixture));
  assert.throws(() => summarizeHeapControl([runs[0], runs[1], runs[0]], fixture));
  assert.throws(() => verifySoak(runs));
  runs[1].at(-1).mode = '--heap';
  assert.throws(() => summarizeHeapControl(runs, fixture));
});

test('heap reports keep per-run changes in bytes and separate thread medians in KiB', () => {
  const runs = heapRuns();
  const report = summarizeHeap(runs, baseline.summary.fixture);
  assert.deepEqual(report.steps, [0, 20, 40, 60, 80, 100, 120]);
  assert.deepEqual(report.main.heapUsed.medianKiB, [1001, 1021, 1041, 1061, 1081, 1101, 1121]);
  assert.deepEqual(report.worker.heapUsed.medianKiB, [1121, 1101, 1081, 1061, 1041, 1021, 1001]);
  assert.deepEqual(report.rssAfter.change20To120Bytes, [0, 100, 200]);
  assert.deepEqual(report.main.codeAndMetadata.change20To120Bytes, [100, 100, 100]);
  assert.deepEqual(report.worker.oldSpace.change20To120Bytes, [-102400, -102400, -102400]);
  assert.throws(() => verifySoak(runs));
  assert.throws(() => summarizeMemory(runs, baseline.summary.fixture));
  assert.throws(() => summarizeHeap(memory.runs, baseline.summary.fixture));
});

test('heap reports reject copied, truncated, contaminated and mixed measurements', () => {
  const [a, b, c] = heapRuns();
  for (const invalid of [
    b.with(1, a[1]), a.toSpliced(5, 1), a.slice(0, -1),
    a.with(0, { ...a[0], node: 'other' }),
    a.with(5, { ...a[5], step: 1 }), a.with(5, { ...a[5], extra: 'private' }),
    a.with(5, { ...a[5], main: { ...a[5].main, codeSpace: -1 } }),
    a.with(5, memory.runs[0][5]), a.with(-1, { event: 'complete', mode: '--memory' }),
  ]) assert.throws(() => summarizeHeap([invalid, b, c], baseline.summary.fixture));
});

function spaceRuns() {
  return heapRuns().map((run, index) => {
    const counters = (step) => ({
      heapUsed: 4000 + index, heapPhysical: 10000 + step, newUsed: 20, newPhysical: 1024 + step,
      oldUsed: 2100, oldPhysical: 4096, largeUsed: 100, largePhysical: 1024, codePhysical: 2048,
    });
    return [
      { ...run[0], mode: '--spaces' }, ...run.slice(1, 5),
      ...Array.from({ length: 10 }, (_, i) => ({
        event: 'spaces', step: i * 20, main: counters(i * 20), worker: counters(180 - i * 20),
        rssAfter: 65536 + index + i,
      })),
      { event: 'complete', mode: '--spaces' },
    ];
  });
}

test('space diagnostics keep both intervals distinct and require an entire second block', () => {
  const runs = spaceRuns();
  const result = summarizeSpaces(runs, baseline.summary.fixture);
  assert.deepEqual(result.main.newPhysical.change20To120Bytes, [100, 100, 100]);
  assert.deepEqual(result.worker.heapPhysical.change120To180Bytes, [-60, -60, -60]);
  assert.deepEqual(result.worker.heapUsed.change120To180Bytes, [0, 0, 0]);
  assert.deepEqual(result.steps, Array.from({ length: 10 }, (_, i) => i * 20));
  const [a, b, c] = runs;
  for (const bad of [a.toSpliced(12, 3), a.toSpliced(-2, 1), a.with(12, a[11]), a.with(5, heapRuns()[0][5]), b]) {
    assert.throws(() => summarizeSpaces([bad, b, c], baseline.summary.fixture));
  }
  assert.throws(() => summarizeHeap(runs, baseline.summary.fixture));
  assert.throws(() => verifySoak(runs));
});

for (const [mode, runs, compute] of [
  ['--spaces', spaceRuns(), summarizeSpaces],
  ['--memory', memory.runs, summarizeMemory],
  ['--heap', heapRuns(), summarizeHeap],
  ['--heap-no-opt', heapRuns('--heap-no-opt'), summarizeHeapControl],
]) {
  test(mode + ' reports validated measurements and never echoes failed logs', () => {
    using dir = mkdtempDisposableSync(join(tmpdir(), 'memory-replay-'));
    const paths = runs.map((events, i) => {
      const path = join(dir.path, String(i));
      writeFileSync(path, events.map((e) => JSON.stringify(e)).join('\n') + '\n');
      return path;
    });
    const script = fileURLToPath(new URL('./benchmark/summary.mjs', import.meta.url));
    const replay = () => spawnSync(process.execPath, [script, mode, ...paths], { encoding: 'utf8' });
    const ok = replay();
    assert.equal(ok.status, 0);
    assert.deepEqual(JSON.parse(ok.stdout), compute(runs, baseline.summary.fixture));
    const original = readFileSync(paths[1], 'utf8');
    for (const extra of ['Error: private diagnostic', '{"event":broken private diagnostic']) {
      writeFileSync(paths[1], original + extra + '\n');
      const result = replay();
      assert.equal(result.status, 1);
      assert.equal(result.stdout, '');
      assert.doesNotMatch(result.stderr, /private diagnostic/);
    }
  });
}
