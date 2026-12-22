import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { isDeepStrictEqual } from 'node:util';
import { acrossRuns, distribution, heapFields, heapSample, median, memorySample, spaceFields, spaceSample } from './metrics.mjs';

const routes = ['dashboard', 'transactions', 'reports'];

// A running log may stop at any prefix. A completed run must also pass
// the mode-specific count and completion checks below or in verify-soak.
export function checkStart(events, expected) {
  if (!isDeepStrictEqual(events[0], expected)) throw new Error('Fixture differs from latency reference');
  if (events.length > 1) {
    const ready = events[1];
    if (ready.event !== 'ready' || Object.keys(ready).length !== 3 ||
        !Number.isFinite(ready.startupMs) || ready.startupMs <= 0 ||
        !Number.isSafeInteger(ready.idleRssKiB) || ready.idleRssKiB <= 0) {
      throw new Error('Invalid startup measurement');
    }
  }
  const firstSample = 2 + routes.length;
  for (const [i, event] of events.slice(2, firstSample).entries()) {
    if (event.event !== 'warmup' || event.name !== routes[i] || Object.keys(event).length !== 3 ||
        !Number.isFinite(event.ms) || event.ms <= 0) throw new Error('Invalid warmup measurement');
  }
  return firstSample;
}

// Compare only the measurements. Changing a file name, startup or export
// does not make a copied set of samples independent.
function checkDistinct(samples, label) {
  for (const [i, run] of samples.entries()) {
    if (samples.slice(0, i).some((prior) => isDeepStrictEqual(prior, run))) {
      throw new Error('Duplicate ' + label + ' run');
    }
  }
}

function diagnosticRuns(runs, fixture, event, validate, mode = '--' + event) {
  assert.equal(runs.length, 3);
  const steps = Array.from({ length: event === 'spaces' ? 10 : 7 }, (_, i) => i * 20);
  const samples = [];
  for (const events of runs) {
    const first = checkStart(events, { ...fixture, mode });
    const rows = events.slice(first, -1);
    if (!isDeepStrictEqual(events.at(-1), { event: 'complete', mode }) ||
        rows.length !== steps.length) throw new Error('Incomplete memory diagnostic');
    for (const [i, row] of rows.entries()) {
      const values = validate({ ...row, type: event + '-sample' });
      if (!isDeepStrictEqual(row, { event, step: steps[i], ...values })) {
        throw new Error('Invalid memory diagnostic step');
      }
    }
    samples.push(rows);
  }
  checkDistinct(samples, 'diagnostic');
  const mediansKiB = (read) => steps.map((_, i) =>
    Math.round(median(samples.map((run) => read(run[i]))) / 1024));
  const sha256 = createHash('sha256').update(JSON.stringify(runs)).digest('hex');
  return { steps, samples, mediansKiB, sha256 };
}

export function summarizeMemory(runs, fixture) {
  const { mediansKiB, sha256 } = diagnosticRuns(runs, fixture, 'memory', memorySample);
  return {
    mainKiB: mediansKiB((r) => r.main.after.heapUsed),
    workerKiB: mediansKiB((r) => r.worker.after.heapUsed),
    // Sum the two heaps in each process before taking the median.
    retainedKiB: mediansKiB((r) => r.main.after.heapUsed + r.worker.after.heapUsed),
    rssAfterKiB: mediansKiB((r) => r.rssAfter),
    sha256,
  };
}

export function summarizeHeap(runs, fixture) {
  return counterSeries(diagnosticRuns(runs, fixture, 'heap', heapSample), heapFields);
}

export function summarizeHeapControl(runs, fixture) {
  return counterSeries(diagnosticRuns(runs, fixture, 'heap', heapSample, '--heap-no-opt'), heapFields);
}

export function summarizeSpaces(runs, fixture) {
  return counterSeries(diagnosticRuns(runs, fixture, 'spaces', spaceSample), spaceFields);
}

function counterSeries({ steps, samples, mediansKiB, sha256 }, fields) {
  const at120 = steps.indexOf(120);
  const at180 = steps.indexOf(180);
  const series = (read) => ({
    medianKiB: mediansKiB(read),
    // Compare two observations from the same process before rounding.
    change20To120Bytes: samples.map((run) => read(run[at120]) - read(run[1])),
    ...(at180 === -1 ? {} : {
      change120To180Bytes: samples.map((run) => read(run[at180]) - read(run[at120])),
    }),
  });
  const thread = (key) => Object.fromEntries(fields.map((field) =>
    [field, series((r) => r[key][field])]));
  return { steps, main: thread('main'), worker: thread('worker'), rssAfter: series((r) => r.rssAfter), sha256 };
}

function one(events, event) {
  const matches = events.filter((r) => r.event === event);
  assert.equal(matches.length, 1, 'Missing or duplicate ' + event);
  return matches[0];
}

function latencyBatches(events, fixture) {
  const first = checkStart(events, fixture);
  const batches = events.slice(first, -2);
  assert.equal(batches.length, routes.length * 2);
  const overlap = events.at(-2);
  const { csvMs, dashboardMs, offset } = overlap;
  assert.ok(overlap.event === 'overlap' && Object.keys(overlap).length === 4 &&
    Number.isFinite(csvMs) && Number.isFinite(dashboardMs) && dashboardMs > 0 &&
    Number.isFinite(offset) && offset >= 0 && offset < csvMs, 'Invalid concurrent export');
  assert.deepEqual(events.at(-1), { event: 'complete', mode: '--latency' });
  return batches;
}

export function summarize(runs) {
  assert.equal(runs.length, 3);
  const fixture = runs[0][0];
  assert.equal(fixture.event, 'fixture');
  assert.equal(Object.keys(fixture).length, 9);
  assert.equal(fixture.mode, '--latency');
  assert.match(fixture.fixture, /^[a-f0-9]{64}$/);
  assert.equal(fixture.total, 100000);
  assert.equal(fixture.users, 20);
  assert.ok(Number.isSafeInteger(fixture.november) && fixture.november > 0);
  for (const key of ['platform', 'arch', 'node']) assert.match(fixture[key], /^\S+$/);

  const batches = runs.map((events) => latencyBatches(events, fixture));
  checkDistinct(batches, 'latency');
  const latency = {};
  let index = 0;
  for (const name of routes) {
    latency[name] = {};
    for (const clients of [1, 20]) {
      latency[name][clients] = acrossRuns(batches.map((run) => {
        const { ms } = run[index];
        assert.ok(Array.isArray(ms) && ms.length === 40 && ms.every((v) => Number.isFinite(v) && v > 0));
        assert.deepEqual(run[index], { event: 'latency', name, clients, ms, ...distribution(ms) });
        return ms;
      }));
      index++;
    }
  }
  const value = (event, field) => median(runs.map((r) => one(r, event)[field]));
  return {
    fixture, latency, startupMs: value('ready', 'startupMs'), idleRssKiB: value('ready', 'idleRssKiB'),
    csvMs: value('overlap', 'csvMs'), duringExportMs: value('overlap', 'dashboardMs'),
  };
}

// Keep minute zero separately. Report six twenty-minute windows, so that
// startup warmup cannot obscure growth in later measurements.
export function summarizeSoak(samples) {
  assert.equal(samples.length, 121, 'Expected a sample at minute zero and every minute through 120');
  for (const [i, point] of samples.entries()) {
    assert.equal(point.minute, i);
    assert.ok(point.elapsedMs >= i * 60000 && point.elapsedMs < (i + 1) * 60000, 'Missing minute');
    assert.ok(Number.isSafeInteger(point.rssKiB) && point.rssKiB > 0);
    assert.ok(Number.isSafeInteger(point.connections) && point.connections >= 0);
    for (const name of routes) {
      assert.ok(Number.isFinite(point.timings[name]) && point.timings[name] > 0);
    }
  }
  const windows = (key) => Array.from({ length: 6 }, (_, i) =>
    median(samples.slice(1 + i * 20, 21 + i * 20).map((sample) => sample[key])));
  return { initial: samples[0], rssKiB: windows('rssKiB'), connections: windows('connections') };
}

export function soakRuns(runs) {
  assert.equal(runs.length, 3);
  const fixture = one(runs[0], 'fixture');
  assert.equal(fixture.mode, '--soak');
  assert.equal(fixture.total, 100000);
  assert.equal(fixture.users, 20);
  assert.match(fixture.fixture, /^[a-f0-9]{64}$/);
  const windows = runs.map((events) => {
    assert.deepEqual(one(events, 'fixture'), fixture);
    assert.equal(one(events, 'complete').mode, '--soak');
    return summarizeSoak(events.filter((e) => e.event === 'soak'));
  });
  const medians = (key) => Array.from({ length: 6 }, (_, i) => median(windows.map((w) => w[key][i])));
  return { fixture, runs: windows, rssKiB: medians('rssKiB'), connections: medians('connections') };
}

export function readEvents(path) {
  const log = readFileSync(path, 'utf8');
  if (/^\w*Error(?: \[\w+\])?:/m.test(log)) throw new Error('Failed benchmark');
  return log.split('\n').filter((line) => line.startsWith('{"event":')).map((line) => JSON.parse(line));
}

if (import.meta.main) {
  const mode = process.argv[2];
  const diagnostic = new Map([
    ['--memory', summarizeMemory], ['--heap', summarizeHeap],
    ['--heap-no-opt', summarizeHeapControl], ['--spaces', summarizeSpaces],
  ]).get(mode);
  const soak = mode === '--soak';
  try {
    const runs = process.argv.slice(soak || diagnostic ? 3 : 2).map(readEvents);
    if (diagnostic) {
      const baseline = JSON.parse(readFileSync(new URL('../node-baseline.json', import.meta.url)));
      console.log(JSON.stringify(diagnostic(runs, baseline.summary.fixture), null, 2));
    } else {
      console.log(JSON.stringify(soak ? soakRuns(runs) : summarize(runs), null, 2));
    }
  } catch {
    console.error('Invalid benchmark observations');
    process.exitCode = 1;
  }
}
