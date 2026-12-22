// Validate the three Node observations against the independently recorded
// latency fixture. Never print response data, connection strings or raw logs.
import { lstatSync, readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { join } from 'node:path';
import { isDeepStrictEqual } from 'node:util';
import { checkStart, readEvents, soakRuns, summarizeSoak } from './benchmark/summary.mjs';
import { describePairs, matchedMemory, pairWindows, processReadings, summarizePairs, summarizeProcess } from './benchmark/process.mjs';
import { liveFields, liveSample, median } from './benchmark/metrics.mjs';

const baseline = JSON.parse(readFileSync(new URL('./node-baseline.json', import.meta.url), 'utf8'));
const expected = { ...baseline.summary.fixture, mode: '--soak' };
const routes = ['dashboard', 'transactions', 'reports'];

function checkSamples(points, event = 'soak') {
  for (const [minute, point] of points.entries()) {
    if (minute > 120 || point.event !== event || Object.keys(point).length !== (event === 'soak' ? 6 : 7) ||
        point.minute !== minute || !Number.isFinite(point.elapsedMs) ||
        Math.floor(point.elapsedMs / 60000) !== minute ||
        !Number.isSafeInteger(point.rssKiB) || point.rssKiB <= 0 ||
        !Number.isSafeInteger(point.connections) || point.connections < 0 ||
        Object.keys(point.timings).length !== routes.length ||
        !routes.every((k) => Number.isFinite(point.timings[k]) && point.timings[k] > 0)) {
      throw new Error('Invalid sample');
    }
    // run.mjs awaits all three requests in order after the minute boundary.
    const duration = routes.reduce((sum, name) => sum + point.timings[name], 0);
    if (duration > point.elapsedMs - minute * 60000) throw new Error('Impossible request timings');
  }
}

function checkRun(events, seen, allowPartial = false) {
  if (allowPartial && !events.length) return;
  const firstSample = checkStart(events, expected);
  if (allowPartial && events.at(-1).event !== 'complete') {
    // Never filter out an unexpected event or fill in a missing sample.
    return checkSamples(events.slice(firstSample));
  }
  if (!isDeepStrictEqual(events.at(-1), { event: 'complete', mode: '--soak' })) {
    throw new Error('Invalid or incomplete measurement sequence');
  }
  const samples = events.slice(firstSample, -1);
  if (samples.length !== 121) throw new Error('Short run');
  checkSamples(samples);
  // Compare the samples, not file names or startup metadata.
  const sequence = JSON.stringify(samples.map((e) => e.elapsedMs));
  if (seen.has(sequence)) throw new Error('Duplicate run');
  seen.add(sequence);
  return samples;
}

export function verifySoak(runs) {
  const seen = new Set();
  for (const events of runs) checkRun(events, seen);
  return summarizeObserved(runs);
}

// Recompute from every original measurement. Checking the digest as well as
// the medians catches a changed timing that leaves every window unchanged.
export function verifyReference(record) {
  const { revision, database } = baseline;
  const { runs } = record;
  const summary = verifySoak(runs);
  const sha256 = createHash('sha256').update(JSON.stringify(runs)).digest('hex');
  if (!isDeepStrictEqual(record, { revision, database, runs, sha256, summary })) {
    throw new Error('Recorded observations differ from their reference');
  }
  return summary;
}

// Only the newer process counters contain cumulative page-ins. Validate
// them in time order across both readings and across minute boundaries.
function checkPairs(samples, pairs, withPageins) {
  let prior = 0;
  function valid(reading) {
    if (!reading || Object.keys(reading).length !== (withPageins ? 3 : 2) ||
        ![reading.residentKiB, reading.footprintKiB].every((n) => Number.isSafeInteger(n) && n > 0)) return false;
    if (withPageins) {
      if (!Number.isSafeInteger(reading.pageins) || reading.pageins < prior) return false;
      prior = reading.pageins;
    }
    return true;
  }
  for (const [minute, p] of pairs.entries()) {
    if (!p || Object.keys(p).length !== 5 || p.minute !== minute || p.afterQueryKiB !== samples[minute].rssKiB ||
        !Number.isFinite(p.gapSeconds) || p.gapSeconds < 25 || p.gapSeconds > 35 ||
        samples[minute].elapsedMs + p.gapSeconds * 1000 >= (minute + 1) * 60000 ||
        !valid(p.after) || !valid(p.idle)) throw new Error('Invalid control pair');
  }
}

// A fourth run with independent OS observations can explain movement in RSS.
// It must never replace a primary run or clear an existing warning.
export function summarizeControl(runs, events, pairs) {
  const seen = new Set();
  for (const run of runs) checkRun(run, seen);
  const original = summarizeObserved(runs);
  const samples = checkRun(events, seen);
  const control = summarizeSoak(samples);
  if (!Array.isArray(pairs) || pairs.length !== 120) throw new Error('Incomplete control pairs');
  checkPairs(samples, pairs, false);
  // Queries cover 0..120. Paired readings stop at 119 because the process
  // exits immediately after the last query. Do not fabricate a final idle value.
  const windows = pairWindows(pairs, describePairs);
  const review = [...original.review, ...warnings(control, 'control')];
  return { control, allPairs: describePairs(pairs), windows, review };
}

export function verifyControl(primary, record) {
  verifyReference(primary);
  const { revision, database } = baseline;
  const { events, pairs } = record;
  const summary = summarizeControl(primary.runs, events, pairs);
  const sha256 = createHash('sha256').update(JSON.stringify({ events, pairs })).digest('hex');
  if (!isDeepStrictEqual(record, { revision, database, events, pairs, sha256, summary })) {
    throw new Error('Recorded control differs from its reference');
  }
  return summary;
}

// A passive control uses the normal minute cadence. Unlike a primary run it
// reads both heaps and adds idle observations only for minutes 0 through 119.
function observationRows(events, partial, system, smoke = false) {
  const mode = smoke ? '--observe-smoke' : '--observe';
  const last = smoke ? 1 : 120;
  const first = checkStart(events, { ...expected, mode });
  const complete = isDeepStrictEqual(events.at(-1), { event: 'complete', mode });
  const data = events.slice(first, complete ? -1 : undefined);
  const queries = [];
  const pairs = [];
  function checkHeap(value) {
    const measured = liveSample({ ...value, type: 'live-sample' });
    if (!isDeepStrictEqual(value, measured)) throw new Error('Unexpected heap counters');
  }
  for (const [index, row] of data.entries()) {
    const minute = Math.floor(index / 2);
    if (index % 2 === 0) {
      checkHeap(row.after);
      queries.push(row);
    } else {
      const query = queries[minute];
      if (minute >= last || row.event !== 'idle' || row.minute !== minute || Object.keys(row).length !== 4 ||
          !Number.isFinite(row.gapMs) || row.gapMs < 29000 || row.gapMs > 35000 ||
          query.elapsedMs + row.gapMs >= (minute + 1) * 60000) throw new Error('Invalid idle observation');
      checkHeap(row.idle);
      pairs.push({ after: query.after, idle: row.idle });
    }
  }
  checkSamples(queries, 'observe');
  if (!complete && !partial || complete && (queries.length !== last + 1 || pairs.length !== last)) {
    throw new Error('Incomplete passive observation');
  }
  const readings = system === undefined ? null : processReadings(system, data.length);
  // Node and the external sampler use different clocks. Both intervals must fit.
  if (readings?.some((r) => r.event === 'idle' &&
      queries[r.minute].elapsedMs + r.gapSeconds * 1000 >= (r.minute + 1) * 60000)) {
    throw new Error('Late process observation');
  }
  return { complete, queries, pairs, readings };
}

export function verifyObservationSmoke(events, system) {
  if (!Array.isArray(system)) throw new Error('Missing smoke readings');
  const { queries, pairs } = observationRows(events, false, system, true);
  return { mode: '--observe-smoke', queries: queries.length, pairs: pairs.length };
}

export function verifyObservation(runs, events, partial = false, system) {
  const seen = new Set();
  for (const run of runs) checkRun(run, seen);
  const original = summarizeObserved(runs);
  if (!events.length && partial) {
    if (system !== undefined) processReadings(system, 0);
    return { queries: 0, pairs: 0 };
  }
  const { complete, queries, pairs, readings } = observationRows(events, partial, system);
  const counts = { queries: queries.length, pairs: pairs.length };
  if (!complete) return counts;
  if (seen.has(JSON.stringify(queries.map((e) => e.elapsedMs)))) throw new Error('Duplicate observation');
  const { rssKiB, connections } = summarizeSoak(queries);
  const windows = pairWindows(pairs, (rows) => {
    const phase = (key) => {
      const thread = (name) => Object.fromEntries(liveFields.map((field) =>
        [field, median(rows.map((p) => p[key][name][field]))]));
      return { rssAfter: median(rows.map((p) => p[key].rssAfter)), main: thread('main'), worker: thread('worker') };
    };
    return { count: rows.length, after: phase('after'), idle: phase('idle') };
  });
  const sha256 = createHash('sha256').update(JSON.stringify(events)).digest('hex');
  return { ...counts, sha256, rssKiB, connections, windows,
    ...(readings ? { system: summarizeProcess(sha256, pairs, readings) } : {}),
    review: [...original.review, ...warnings({ rssKiB, connections }, 'observe')] };
}

function warnings(windows, run) {
  return ['rssKiB', 'connections'].filter((metric) => {
    const [a, b, c] = windows[metric].slice(-3);
    return a < b && b < c;
  }).map((metric) => ({ run, metric }));
}

function summarizeObserved(runs) {
  const report = soakRuns(runs);
  // A rising series merits review even when hidden by the three-run median.
  const review = report.runs.flatMap((windows, index) => warnings(windows, index + 1));
  return { ...report, review };
}

function readRun(directory, index, strict) {
  const path = join(directory, 'soak-' + index + '.log');
  const file = lstatSync(path, { throwIfNoEntry: false });
  if (!file) return [];
  if (!file.isFile()) throw new Error('Expected a regular log file');
  return strict ? readTrace(path) : readEvents(path);
}

function readPairs(directory, index) {
  const folder = join(directory, 'soak-' + index);
  const file = join(folder, 'system.jsonl');
  const parent = lstatSync(folder, { throwIfNoEntry: false });
  if (parent && !parent.isDirectory()) throw new Error('Expected a process directory');
  const trace = lstatSync(file, { throwIfNoEntry: false });
  if (trace && !trace.isFile()) throw new Error('Expected a process file');
  return trace ? readTrace(file) : [];
}

function checkTrace(events, pairs) {
  const samples = events.filter((e) => e.event === 'soak');
  // Readings follow the query by about 30 s. Minute 120 has no idle partner.
  const n = samples.length;
  if (!Array.isArray(pairs) || pairs.length < n - 1 || pairs.length > Math.min(120, n)) {
    throw new Error('Unmatched process readings');
  }
  checkPairs(samples, pairs, true);
}

// A parser error can quote private input. Only expose a fixed relative name.
class PairedInputError extends Error {}

function pairedInput(index, suffix, read) {
  try {
    return read();
  } catch {
    throw new PairedInputError(' in soak-' + index + suffix);
  }
}

// Live logs and saved records must follow exactly the same pairing rules.
export function verifyPaired(runs, traces, allowPartial = false) {
  if (!Array.isArray(runs) || runs.length !== 3 || !Array.isArray(traces) || traces.length !== 3) {
    throw new Error('Expected three paired runs');
  }
  const primary = JSON.parse(readFileSync(new URL('./node-soak.json', import.meta.url), 'utf8'));
  const previous = { revision: primary.revision, sha256: primary.sha256, review: verifyReference(primary).review };
  const seen = new Set();
  for (const run of primary.runs) checkRun(run, seen);
  for (const [index, run] of runs.entries()) {
    if (!Array.isArray(run)) throw new Error('Expected an event sequence');
    pairedInput(index + 1, '.log', () => checkRun(run, seen, allowPartial));
    pairedInput(index + 1, '/system.jsonl', () => checkTrace(run, traces[index]));
  }
  if (runs.some((run) => run.at(-1)?.event !== 'complete')) {
    return { progress: runs.map((run, i) =>
      run.filter((e) => e.event === 'soak').length + '/121 queries ' + traces[i].length + '/120 pairs') };
  }
  const matched = {
    previous: primary.runs.map((events) => matchedMemory(events)),
    current: runs.map((events, i) => matchedMemory(events, traces[i])),
  };
  return { summary: { ...summarizeObserved(runs), previous, process: traces.map(summarizePairs), matched } };
}

export function readPairedDirectory(directory) {
  if (!lstatSync(directory).isDirectory()) throw new Error('Expected a directory');
  const indices = [1, 2, 3];
  const runs = indices.map((i) => pairedInput(i, '.log', () => readRun(directory, i, true)));
  const traces = indices.map((i) => pairedInput(i, '/system.jsonl', () => readPairs(directory, i)));
  return { runs, traces, ...verifyPaired(runs, traces, true) };
}

export function printReport(report) {
  console.log(JSON.stringify(report, null, 2));
  if (report.review.length || report.previous?.review.length) process.exitCode = 3;
}

export function printProgress(progress) {
  console.error('Incomplete observations: ' + progress.join(', '));
  process.exitCode = 2;
}

function checkDirectory(directory, paired = false) {
  let source = '';
  try {
    if (paired) {
      const result = readPairedDirectory(directory);
      return result.progress ? printProgress(result.progress) : printReport(result.summary);
    }
    if (!lstatSync(directory).isDirectory()) {
      throw new Error('Expected the directory containing the three log files');
    }
    const seen = new Set();
    const runs = [1, 2, 3].map((i) => {
      source = ' in soak-' + i + '.log';
      const events = readRun(directory, i, false);
      checkRun(events, seen, true);
      return events;
    });
    source = '';
    if (runs.some((run) => run.at(-1)?.event !== 'complete')) {
      printProgress(runs.map((run) => run.filter((e) => e.event === 'soak').length + '/121'));
    } else {
      printReport(summarizeObserved(runs));
    }
  } catch (error) {
    if (error instanceof PairedInputError) source = error.message;
    console.error('Invalid Node observations' + source);
    process.exitCode = 1;
  }
}

// Do not skip a malformed line in either half of a paired trace.
export function readTrace(path) {
  const lines = readFileSync(path, 'utf8').split(/\r?\n/);
  if (lines.at(-1) === '') lines.pop();
  return lines.map((line) => JSON.parse(line));
}

if (import.meta.main) {
  if (process.argv.length === 4 && process.argv[2] === '--paired') {
    checkDirectory(process.argv[3], true);
  } else if ([4, 5].includes(process.argv.length) && process.argv[2] === '--observe') {
    try {
      const primary = JSON.parse(readFileSync(new URL('./node-soak.json', import.meta.url), 'utf8'));
      verifyReference(primary);
      const report = process.argv.length === 5
        ? verifyObservation(primary.runs, readTrace(process.argv[3]), true, readTrace(process.argv[4]))
        : verifyObservation(primary.runs, readEvents(process.argv[3]), true);
      if (report.review) printReport(report);
      else {
        console.error('Incomplete observation: ' + report.queries + '/121 queries, ' + report.pairs + '/120 pairs');
        process.exitCode = 2;
      }
    } catch {
      console.error('Invalid passive observation');
      process.exitCode = 1;
    }
  } else if (process.argv.length !== 3) {
    console.error('Expected a directory, --paired <directory>, --reference, --control or --observe <file> [process.jsonl]');
    process.exitCode = 1;
  } else if (['--reference', '--control'].includes(process.argv[2])) {
    try {
      const read = (name) => JSON.parse(readFileSync(new URL(name, import.meta.url), 'utf8'));
      const primary = read('./node-soak.json');
      printReport(process.argv[2] === '--control'
        ? verifyControl(primary, read('./node-control.json'))
        : verifyReference(primary));
    } catch {
      console.error('Invalid recorded Node observations');
      process.exitCode = 1;
    }
  } else {
    checkDirectory(process.argv[2]);
  }
}
