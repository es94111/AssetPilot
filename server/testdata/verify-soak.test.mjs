import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempDisposableSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import test from 'node:test';
import { verifySoak, verifyReference, summarizeControl, verifyControl, verifyObservation } from './verify-soak.mjs';
import { createHash } from 'node:crypto';

const fixture = JSON.parse(readFileSync(new URL('./node-baseline.json', import.meta.url), 'utf8')).summary.fixture;

// Synthetic measurements for validation tests only. They never enter the reference file.
function run(index) {
  return [
    { ...fixture, mode: '--soak' },
    { event: 'ready', startupMs: 1200, idleRssKiB: 24000 },
    ...['dashboard', 'transactions', 'reports'].map((name) => ({ event: 'warmup', name, ms: 10 })),
    ...Array.from({ length: 121 }, (_, minute) => ({
      event: 'soak', minute, elapsedMs: minute * 60000 + 150 + index,
      rssKiB: 10000 + index * 1000, connections: 1 + index,
      timings: { dashboard: 60, transactions: 20, reports: 30 },
    })),
    { event: 'complete', mode: '--soak' },
  ];
}

test('all three long runs must match the latency reference even when they agree with each other', () => {
  for (const mismatch of [
    { fixture: '0'.repeat(64) }, { platform: 'other' }, { arch: 'other' },
    { node: 'other' }, { november: 1 }, { mode: '--memory' },
  ]) {
    const runs = [run(1), run(2), run(3)];
    for (const events of runs) Object.assign(events[0], mismatch);
    assert.throws(() => verifySoak(runs), /latency reference/);
  }
  const report = verifySoak([run(1), run(2), run(3)]);
  assert.deepEqual(report.rssKiB, Array(6).fill(12000));
  assert.deepEqual(report.connections, Array(6).fill(3));
});

test('three copies of one run cannot stand in for three independent measurements', () => {
  const copy = structuredClone(run(1));
  copy[1].startupMs += 100;
  assert.throws(() => verifySoak([run(1), run(2), copy]), /Duplicate/);
});

test('truncated, reordered and incomplete records fail before acceptance', () => {
  const a = run(1), b = run(2), c = run(3);
  for (const bad of [c.slice(0, -1), c.slice(0, -2).concat(c.at(-1)), [c[0], c.at(-1), ...c.slice(1, -1)],
    c.with(8, c[9]), c.with(10, { ...c[10], elapsedMs: String(c[10].elapsedMs) }),
    c.with(11, { ...c[11], timings: { dashboard: 1, reports: 2 } }), c.filter((e) => e.event !== 'ready')]) {
    assert.throws(() => verifySoak([a, b, bad]));
  }
  assert.throws(() => verifySoak([a, b]));
});

test('a complete run requires valid startup, warmup, sequential timings and completion metadata', () => {
  const events = run(1);
  const invalid = [
    events.with(1, { event: 'ready', idleRssKiB: 24000 }),
    events.with(1, { ...events[1], idleRssKiB: -1 }),
    events.with(1, { ...events[1], private: 'diagnostic' }),
    events.with(2, { event: 'warmup', name: 'dashboard' }),
    events.with(3, { ...events[3], ms: 0 }),
    events.with(4, { ...events[4], private: 'diagnostic' }),
    events.with(-1, { ...events.at(-1), private: 'diagnostic' }),
    // Each request fits individually but the three sequential requests do not.
    events.with(6, { ...events[6], timings: { dashboard: 80, transactions: 40, reports: 40 } }),
  ];
  for (const bad of invalid) assert.throws(() => verifySoak([bad, run(2), run(3)]));
});

test('keep rising RSS or connections visible even if the other two runs are flat', () => {
  for (const metric of ['rssKiB', 'connections']) {
    const a = run(1);
    for (const point of a.filter((e) => e.event === 'soak')) {
      // The second half rises after a flat first hour.
      point[metric] += Math.max(0, point.minute - 60);
    }
    const report = verifySoak([a, run(2), run(3)]);
    assert.deepEqual(report.review, [{ run: 1, metric }]);
  }
  assert.deepEqual(verifySoak([run(1), run(2), run(3)]).review, []);
});

function controlPairs(events) {
  return events.slice(5, -2).map(({ minute, rssKiB }) => ({
    minute, afterQueryKiB: rssKiB, gapSeconds: 30,
    after: { residentKiB: rssKiB, footprintKiB: 16000 },
    idle: { residentKiB: rssKiB - 128, footprintKiB: 16000 },
  }));
}

test('control keeps the original warning and pairs minute zero through 119 without filling minute 120', () => {
  const runs = [run(1), run(2), run(3)];
  const events = run(4);
  for (const e of runs[0].slice(5, -1)) e.rssKiB += e.minute;
  for (const e of events.slice(5, -1)) e.connections += e.minute;
  const pairs = controlPairs(events);
  pairs[0].idle.footprintKiB -= 1;
  pairs[119].idle.residentKiB += 256;
  const report = summarizeControl(runs, events, pairs);
  assert.deepEqual(report.review, [{ run: 1, metric: 'rssKiB' }, { run: 'control', metric: 'connections' }]);
  assert.equal(report.allPairs.count, 120);
  assert.equal(report.allPairs.residentDrops, 119);
  assert.equal(report.allPairs.dropsWithoutFootprintDrop, 118);
  assert.deepEqual(report.windows.map((w) => w.count), [20, 20, 20, 20, 20, 19]);
  assert.equal(report.windows[0].dropsWithoutFootprintDrop, 20);
  assert.equal(report.windows.at(-1).residentDrops, 18);
  assert.equal(report.windows.at(-1).idleFootprintKiB, 16000);
  assert.deepEqual(verifySoak(runs).review, [{ run: 1, metric: 'rssKiB' }]);
});

test('reject copied runs, misaligned observations and nonnumeric or extra control data', () => {
  const runs = [run(1), run(2), run(3)];
  const events = run(4);
  const pairs = controlPairs(events);
  assert.throws(() => summarizeControl(runs, runs[2], controlPairs(runs[2])), /Duplicate/);
  assert.throws(() => summarizeControl(runs.slice(1), events, pairs));
  for (const bad of [pairs.slice(1), [...pairs, pairs[0]], pairs.with(2, pairs[1]),
    ...[{ gapSeconds: 24.9 }, { gapSeconds: 35.1 }, { gapSeconds: '30' }, { gapSeconds: NaN },
      { afterQueryKiB: 1 }, { after: { ...pairs[0].after, residentKiB: -1 } },
      { idle: { ...pairs[0].idle, footprintKiB: 0 } }, { idle: { ...pairs[0].idle, vm: {} } },
      { private: 'diagnostic' }].map((change) => pairs.with(0, { ...pairs[0], ...change })),
  ]) assert.throws(() => summarizeControl(runs, events, bad), /control pair/);
});

function checkLogs(...args) {
  return spawnSync(process.execPath, [fileURLToPath(new URL('./verify-soak.mjs', import.meta.url)), ...args],
    { encoding: 'utf8' });
}

test('replay the measured fa7d3099 runs with process readings and alerts for both builds', () => {
  const path = fileURLToPath(new URL('./node-soak-fa7d3099.json', import.meta.url));
  const result = spawnSync(process.execPath, [
    fileURLToPath(new URL('./paired-soak.mjs', import.meta.url)), '--replay', path,
  ], { encoding: 'utf8' });
  assert.equal(result.status, 3, result.stderr);
  const record = JSON.parse(readFileSync(path, 'utf8'));
  const report = JSON.parse(result.stdout);
  // Anchor the build and all raw samples, including timings that do not affect a median.
  assert.equal(record.sha256, 'a25d99ae7c15864fa264cfcd00fa9f6eb820991218e9c733f588502d7bc9d1fa');
  assert.deepEqual(report, record.summary);
  assert.deepEqual(report.previous.review, [{ run: 1, metric: 'rssKiB' }]);
  assert.deepEqual(report.review, [{ run: 1, metric: 'rssKiB' }]);
  for (const [i, run] of record.runs.entries()) {
    const queries = run.filter((e) => e.event === 'soak');
    assert.equal(queries.length, 121);
    assert.ok(queries.every((q) => q.connections === 1));
    const { allPairs, windows, pageins } = report.process[i];
    assert.deepEqual(windows.map((w) => w.count), [20, 20, 20, 20, 20, 19]);
    assert.equal(allPairs.count, 120);
    assert.equal(allPairs.idlePageins + allPairs.betweenPairsPageins, pageins);
    const first = record.traces[i][0];
    assert.equal(windows.reduce((sum, w) => sum + w.idlePageins + w.betweenPairsPageins,
      first.idle.pageins - first.after.pageins), pageins);
  }
});

test('replay an independent control without suppressing the recorded primary warning', () => {
  const read = (file) => JSON.parse(readFileSync(new URL(file, import.meta.url)));
  const primary = read('./node-soak.json');
  const control = read('./node-control.json');
  const report = verifyControl(primary, control);
  const result = checkLogs('--control');
  assert.equal(result.status, 3);
  assert.deepEqual(JSON.parse(result.stdout), report);
  assert.deepEqual(report.review.filter((p) => p.run !== 'control'), primary.summary.review);
  assert.equal(report.allPairs.count, 120);
  // Changing even an unreported interval must invalidate the digest.
  const changed = structuredClone(control);
  changed.pairs[10].gapSeconds += 0.001;
  assert.throws(() => verifyControl(primary, changed), /differs/);
  assert.throws(() => verifyControl(primary, { ...control, database: 'other' }));
  assert.throws(() => verifyControl(primary, { ...control, summary: { ...report, review: [] } }));
  assert.throws(() => verifyControl({ ...primary, revision: 'other' }, control));
});

function writeRun(dir, index, events) {
  writeFileSync(join(dir, 'soak-' + index + '.log'), 'startup diagnostic\n' +
    events.map((event) => JSON.stringify(event)).join('\n') + '\n');
}

function writeTraceRun(dir, index, events) {
  writeFileSync(join(dir, 'soak-' + index + '.log'), events.map((e) => JSON.stringify(e) + '\n').join(''));
}

test('paired runs never skip malformed lines on either side of a reading', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'verify-pairs-'));
  const prefix = run(1).slice(0, 6);
  const rows = processPairs(run(1)).slice(0, 1);
  for (const file of ['soak-1.log', 'soak-1/system.jsonl']) {
    writeTraceRun(dir.path, 1, prefix);
    writePairs(dir.path, 1, rows);
    writeFileSync(join(dir.path, file), 'do-not-print\n', { flag: 'a' });
    const result = checkLogs('--paired', dir.path);
    assert.equal(result.status, 1);
    assert.ok(result.stderr.includes(file));
    assert.equal(result.stdout, '');
    assert.doesNotMatch(result.stderr, /do-not-print/);
  }
});

function processPairs(events) {
  return controlPairs(events).map((row, i) => ({
    ...row, after: { ...row.after, pageins: 2 * i }, idle: { ...row.idle, pageins: 2 * i + 1 },
  }));
}

function writePairs(dir, index, pairs) {
  const folder = join(dir, 'soak-' + index);
  mkdirSync(folder, { recursive: true });
  writeFileSync(join(folder, 'system.jsonl'), pairs.map((p) => JSON.stringify(p) + '\n').join(''));
}

test('paired runs allow only the current minute to await an idle reading', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'verify-pairs-'));
  const events = run(1);
  const rows = processPairs(events);
  writeTraceRun(dir.path, 1, events.slice(0, 7));
  for (const count of [1, 2]) {
    writePairs(dir.path, 1, rows.slice(0, count));
    const result = checkLogs('--paired', dir.path);
    assert.equal(result.status, 2);
    assert.match(result.stderr, new RegExp('2/121.*' + count + '/120'));
  }
  for (const invalid of [[], rows.slice(0, 3), [rows[1]], [{ ...rows[0], afterQueryKiB: 1 }],
    [{ ...rows[0], gapSeconds: 36 }], [{ ...rows[0], idle: { ...rows[0].idle, pageins: -1 } }],
    [rows[0], { ...rows[1], after: { ...rows[1].after, pageins: 0 } }],
    [{ ...rows[0], idle: { ...rows[0].idle, extra: 'do-not-print' } }]]) {
    writePairs(dir.path, 1, invalid);
    const result = checkLogs('--paired', dir.path);
    assert.equal(result.status, 1);
    assert.equal(result.stdout, '');
    assert.doesNotMatch(result.stderr, /do-not-print/);
  }
});

test('idle readings must precede the next scheduled query in live and saved runs', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'verify-pairs-'));
  const events = run(1);
  const rows = processPairs(events);
  const query = events.find((row) => row.minute === 61);
  query.elapsedMs = 62 * 60000 - 30001;
  const partial = events.slice(0, events.indexOf(query) + 1);
  writeTraceRun(dir.path, 1, partial);
  writePairs(dir.path, 1, rows.slice(0, query.minute + 1));
  assert.equal(checkLogs('--paired', dir.path).status, 2);
  query.elapsedMs += 1;
  writeTraceRun(dir.path, 1, partial);
  assert.equal(checkLogs('--paired', dir.path).status, 1);

  const { file, save } = pairedArchive(dir.path);
  writeCompletedTraces(dir.path);
  writeTraceRun(dir.path, 1, events);
  assert.equal(save().status, 1);
  assert.throws(() => readFileSync(file), { code: 'ENOENT' });
});

test('paired runs check all three traces and preserve the original and new alerts separately', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'verify-pairs-'));
  for (const index of [1, 2, 3]) {
    const events = run(index);
    if (index === 2) for (const event of events.filter((e) => e.event === 'soak')) event.connections += event.minute;
    writeTraceRun(dir.path, index, events);
    writePairs(dir.path, index, processPairs(events));
  }
  const checked = checkLogs('--paired', dir.path);
  assert.equal(checked.status, 3);
  const report = JSON.parse(checked.stdout);
  assert.deepEqual(report.review, [{ run: 2, metric: 'connections' }]);
  assert.deepEqual(report.previous.review, [{ run: 1, metric: 'rssKiB' }]);
  assert.equal(report.process.length, 3);
  for (const summary of report.process) {
    assert.equal(summary.allPairs.count, 120);
    assert.equal(summary.pageins, 239);
    assert.deepEqual(summary.windows.map((w) => w.count), [20, 20, 20, 20, 20, 19]);
  }
  writeTraceRun(dir.path, 2, run(2));
  const stable = checkLogs('--paired', dir.path);
  assert.equal(stable.status, 3); // previous review is still open
  assert.deepEqual(JSON.parse(stable.stdout).review, []);
  writePairs(dir.path, 1, processPairs(run(1)).slice(0, -1));
  assert.equal(checkLogs('--paired', dir.path).status, 1);
  writePairs(dir.path, 1, processPairs(run(3)));
  assert.equal(checkLogs('--paired', dir.path).status, 1);
  const primary = JSON.parse(readFileSync(new URL('./node-soak.json', import.meta.url)));
  writeTraceRun(dir.path, 1, primary.runs[0]);
  writePairs(dir.path, 1, processPairs(primary.runs[0]));
  assert.equal(checkLogs('--paired', dir.path).status, 1);
});

test('match the same users across the last three rotations without filling the last idle sample', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'paired-'));
  const { save, replay } = pairedArchive(dir.path);
  writeCompletedTraces(dir.path);
  const events = run(1);
  const samples = events.filter((e) => e.event === 'soak');
  // Nineteen descending series and one rising series ending at minute 120.
  // The median of the individual differences is not the difference of medians.
  for (let i = 0; i < 19; i++) {
    samples[61 + i].rssKiB = 2000 + i * 10;
    samples[81 + i].rssKiB = 1999 + i * 10;
    samples[101 + i].rssKiB = 1998 + i * 10;
  }
  samples[80].rssKiB = 1000;
  samples[100].rssKiB = 2000;
  samples[120].rssKiB = 3000;
  const pairs = processPairs(events);
  pairs[81].idle.footprintKiB++;
  pairs[101].idle.footprintKiB += 2;
  pairs[119].idle.footprintKiB++; // Ended higher but tied on the first step.
  writeTraceRun(dir.path, 1, events);
  writePairs(dir.path, 1, pairs);
  const result = save();
  assert.equal(result.status, 3);
  assert.equal(replay().stdout, result.stdout);
  const { matched, previous, review } = JSON.parse(result.stdout);
  assert.deepEqual(matched.current[0], {
    rssKiB: { count: 20, rising: 1, higher: 1, medianChange: -2 },
    idleResidentKiB: { count: 19, rising: 0, higher: 0, medianChange: -2 },
    idleFootprintKiB: { count: 19, rising: 1, higher: 2, medianChange: 0 },
    rssAndIdleFootprintRising: 0,
  });
  assert.deepEqual(matched.previous[0], {
    rssKiB: { count: 20, rising: 5, higher: 12, medianChange: 44224 },
  });
  assert.deepEqual(previous.review, [{ run: 1, metric: 'rssKiB' }]);
  assert.deepEqual(review, [{ run: 3, metric: 'connections' }]);
});

test('a same-user rise is counted jointly only if both metrics rise for that user', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'paired-'));
  writeCompletedTraces(dir.path);
  const events = run(1);
  for (const row of events.filter((e) => e.event === 'soak')) row.rssKiB += row.minute;
  const pairs = processPairs(events);
  pairs[99].idle.footprintKiB++;
  pairs[119].idle.footprintKiB += 2;
  writeTraceRun(dir.path, 1, events);
  writePairs(dir.path, 1, pairs);
  const result = checkLogs('--paired', dir.path);
  assert.equal(result.status, 3);
  const { matched, review } = JSON.parse(result.stdout);
  assert.deepEqual(matched.current[0].rssKiB, { count: 20, rising: 20, higher: 20, medianChange: 40 });
  assert.equal(matched.current[0].rssAndIdleFootprintRising, 1);
  assert.equal(matched.current[1].rssAndIdleFootprintRising, 0);
  assert.deepEqual(review, [{ run: 1, metric: 'rssKiB' }, { run: 3, metric: 'connections' }]);
});

test('pageins between pairs belong to the next minute, including at a window boundary', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'paired-'));
  const { save, replay } = pairedArchive(dir.path);
  writeCompletedTraces(dir.path);
  const pairs = processPairs(run(1));
  let count = 100; // Exclude pageins before the initial query sample.
  for (const { minute, after, idle } of pairs) {
    if (minute === 21) count += 7;
    if (minute === 119) count += 11;
    after.pageins = count;
    if (minute === 0 || minute === 20 || minute === 119) count += 3;
    idle.pageins = count;
  }
  writePairs(dir.path, 1, pairs);
  const saved = save();
  assert.equal(saved.status, 3);
  assert.equal(replay().stdout, saved.stdout);
  const { pageins, allPairs, windows } = JSON.parse(saved.stdout).process[0];
  assert.equal(pageins, 27);
  assert.equal(allPairs.idlePageins, 9);
  assert.equal(allPairs.betweenPairsPageins, 18);
  assert.deepEqual(windows.map((w) => w.idlePageins), [3, 0, 0, 0, 0, 3]);
  assert.deepEqual(windows.map((w) => w.betweenPairsPageins), [0, 7, 0, 0, 0, 11]);
});

test('check the revision, raw measurements and review flags of a stored reference', () => {
  const { revision, database } = JSON.parse(readFileSync(new URL('./node-baseline.json', import.meta.url)));
  const runs = [run(1), run(2), run(3)];
  for (const point of runs[0].filter((event) => event.event === 'soak')) point.rssKiB += point.minute;
  const sha256 = createHash('sha256').update(JSON.stringify(runs)).digest('hex');
  const summary = verifySoak(runs);
  const record = { revision, database, runs, sha256, summary };
  assert.deepEqual(verifyReference(record), summary);
  assert.throws(() => verifyReference({ ...record, revision: 'other' }));
  assert.throws(() => verifyReference({ ...record, database: 'other' }));
  assert.throws(() => verifyReference({ ...record, summary: { ...summary, review: [] } }));
  assert.throws(() => verifyReference({ ...record, private: 'diagnostic' }));
  // This change alone cannot move any twenty-minute median.
  runs[1][10].timings.dashboard += 1;
  assert.deepEqual(verifySoak(runs), summary);
  assert.throws(() => verifyReference(record));
});

test('replay all 363 Node samples and surface the same warnings as the original run', () => {
  const stored = JSON.parse(readFileSync(new URL('./node-soak.json', import.meta.url), 'utf8'));
  const report = verifyReference(stored);
  assert.equal(stored.runs.flat().filter((event) => event.event === 'soak').length, 363);
  const replay = checkLogs('--reference');
  assert.equal(replay.status, report.review.length ? 3 : 0);
  assert.deepEqual(JSON.parse(replay.stdout), report);
});

test('the CLI distinguishes an active run from a finished three-run observation', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'verify-soak-'));
  writeRun(dir.path, 1, run(1).slice(0, 8));
  const active = checkLogs(dir.path);
  assert.equal(active.status, 2);
  assert.equal(active.stdout, '');
  assert.match(active.stderr, /3\/121, 0\/121, 0\/121/);
  for (const i of [1, 2, 3]) writeRun(dir.path, i, run(i));
  const done = checkLogs(dir.path);
  assert.equal(done.status, 0);
  assert.deepEqual(JSON.parse(done.stdout).rssKiB, Array(6).fill(12000));
});

test('partial runs accept only a prefix of the actual benchmark sequence', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'verify-soak-'));
  const events = run(1).slice(0, 8);
  for (let length = 1; length <= events.length; length++) {
    writeRun(dir.path, 1, events.slice(0, length));
    assert.equal(checkLogs(dir.path).status, 2);
  }
  for (const invalid of [
    events.toSpliced(1, 1), events.with(2, events[3]), events.toSpliced(6, 0, events[1]),
    events.with(3, { ...events[3], ms: '10' }),
    events.with(6, { ...events[6], elapsedMs: 60099 }),
  ]) {
    writeRun(dir.path, 1, invalid);
    assert.equal(checkLogs(dir.path).status, 1);
  }
});

test('a bad fixture, missing minute or failed child is an error even before the last run starts', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'verify-soak-'));
  const events = run(1).slice(0, 8);
  for (const invalid of [
    events.with(0, { ...events[0], node: 'different' }),
    events.with(6, events[7]),
    events.with(6, { ...events[6], elapsedMs: 10 }),
    events.with(6, { ...events[6], timings: { reports: 1 } }),
    [...events, { event: 'complete', mode: '--soak' }],
  ]) {
    writeRun(dir.path, 1, invalid);
    assert.equal(checkLogs(dir.path).status, 1);
  }
  writeFileSync(join(dir.path, 'soak-1.log'), 'Error: Local benchmark failed\n');
  assert.equal(checkLogs(dir.path).status, 1);
});

test('report flags a rising series without returning private data or success', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'verify-soak-'));
  for (const i of [1, 2, 3]) writeRun(dir.path, i, run(i));
  const rising = run(2);
  for (const point of rising.filter((event) => event.event === 'soak')) point.rssKiB += point.minute;
  writeRun(dir.path, 2, rising);
  const result = checkLogs(dir.path);
  assert.equal(result.status, 3);
  assert.deepEqual(JSON.parse(result.stdout).review, [{ run: 2, metric: 'rssKiB' }]);
  const extra = run(2);
  extra[5].private = 'private diagnostic';
  writeRun(dir.path, 2, extra);
  const unsafe = checkLogs(dir.path);
  assert.equal(unsafe.status, 1);
  assert.doesNotMatch(unsafe.stdout + unsafe.stderr, /private diagnostic/);
});

test('an invalid run is identified for retest without disclosing log contents', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'verify-soak-'));
  writeRun(dir.path, 1, run(1));
  writeFileSync(join(dir.path, 'soak-2.log'), '{"event":broken private diagnostic');
  const result = checkLogs(dir.path);
  assert.equal(result.status, 1);
  assert.equal(result.stdout, '');
  assert.match(result.stderr, /soak-2\.log/);
  assert.doesNotMatch(result.stderr, /private diagnostic/);
});

test('detect a copied completed run even while run three is still in progress', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'verify-soak-'));
  writeRun(dir.path, 1, run(1));
  writeRun(dir.path, 2, run(1));
  writeRun(dir.path, 3, run(3).slice(0, 9));
  const result = checkLogs(dir.path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /soak-2\.log/);
});

// Synthetic pairs exercise clock, mode and completeness checks, never the saved measurements.
function observation() {
  const rows = run(4);
  const usage = (n) => ({
    heapUsed: n, heapPhysical: 100000, newUsed: 1, newPhysical: 2048,
    oldUsed: n - 1, oldPhysical: 30000, largeUsed: 0, largePhysical: 0,
    codePhysical: 4096, external: 256, arrayBuffers: 64,
  });
  const pair = (minute) => ({ main: usage((minute + 1) * 1024), worker: usage(8192), rssAfter: 900000 });
  return [
    { ...rows[0], mode: '--observe' }, ...rows.slice(1, 5),
    ...rows.slice(5, -1).flatMap((row) => [
      { ...row, event: 'observe', after: pair(row.minute) },
      { event: 'idle', minute: row.minute, gapMs: 30001, idle: pair(0) },
    ]).slice(0, -1),
    { event: 'complete', mode: '--observe' },
  ];
}

test('passive observation pairs only matching minutes and preserves earlier warnings', () => {
  const events = observation();
  const runs = [run(1), run(2), run(3)];
  for (const point of runs[0].slice(5, -1)) point.rssKiB += point.minute;
  const result = verifyObservation(runs, events);
  assert.deepEqual(result.review, [{ run: 1, metric: 'rssKiB' }]);
  assert.deepEqual(result.windows.map((w) => w.count), [20, 20, 20, 20, 20, 19]);
  assert.equal(result.windows[0].after.main.heapUsed, 11.5 * 1024);
  assert.equal(result.windows[5].after.main.heapUsed, 111 * 1024);
  assert.equal(result.windows[5].idle.main.heapUsed, 1024);
  assert.equal(result.windows[5].idle.worker.heapUsed, 8192);
  assert.equal(result.pairs, 120);
  assert.equal(result.queries, 121);
  assert.equal(result.sha256, createHash('sha256').update(JSON.stringify(events)).digest('hex'));
  assert.throws(() => verifySoak([runs[0], runs[1], events]));
  for (const point of events.filter((e) => e.event === 'observe')) point.connections += point.minute;
  assert.deepEqual(verifyObservation(runs, events).review.at(-1), { run: 'observe', metric: 'connections' });
});

test('a short control, bad clock, mixed probe, reused run or invalid pair cannot count', () => {
  const events = observation();
  const runs = [run(1), run(2), run(3)];
  const after = events[5].after;
  for (const bad of [
    events.slice(0, -1), events.toSpliced(6, 1), events.toSpliced(-2, 1),
    events.with(0, { ...events[0], mode: '--observe-smoke' }),
    events.with(6, events[8]), events.with(5, { ...events[5], elapsedMs: 1 }),
    events.with(5, { ...events[5], elapsedMs: 31000 }),
    events.with(6, { ...events[6], gapMs: 1000 }), events.with(6, { ...events[6], gapMs: 35001 }),
    events.with(6, { ...events[6], idle: { ...after, extra: 'unexpected' } }),
    events.with(5, { ...events[5], after: { ...after, worker: { ...after.worker, external: -1 } } }),
    events.with(7, { ...events[7], after: { ...after, main: { ...after.main, arrayBuffers: null } } }),
    events.map((e) => e.event === 'observe' ? { ...e, elapsedMs: e.elapsedMs - 1 } : e),
    events.toSpliced(-1, 0, { ...events[6], minute: 120 }),
  ]) assert.throws(() => verifyObservation(runs, bad));
});

test('passive control CLI rejects a short run, reports progress and keeps the primary alert', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'verify-live-'));
  const file = join(dir.path, 'events.log');
  const events = observation();
  const check = (rows) => {
    writeFileSync(file, rows.map((r) => JSON.stringify(r)).join('\n') + '\n');
    return checkLogs('--observe', file);
  };
  assert.equal(check(events.slice(0, 6)).status, 2);
  assert.equal(check(events.slice(0, 7)).status, 2);
  assert.equal(check(events.slice(0, -1)).status, 2);
  assert.equal(check(events.with(6, events[8])).status, 1);
  assert.equal(check(events.toSpliced(7, 0, { event: 'complete', mode: '--observe' })).status, 1);
  assert.equal(check(events.toSpliced(7, events.length - 8)).status, 1);
  const complete = check(events);
  assert.equal(complete.status, 3);
  const report = JSON.parse(complete.stdout);
  assert.equal(report.pairs, 120);
  assert.deepEqual(report.review, [{ run: 1, metric: 'rssKiB' }]);
});

function processRows(events) {
  return events.filter((r) => ['observe', 'idle'].includes(r.event)).map(({ event, minute }, i) => {
    const idle = event === 'idle';
    return { event, minute, ...(idle ? { gapSeconds: 30 } : {}),
      os: { residentKiB: (idle ? 900 : 1000) + minute, footprintKiB: 750 + minute, pageins: 100 + i } };
  });
}

test('both single and paired APIs accept only matched prefixes without publishing partial statistics', () => {
  const runs = [run(1), run(2), run(3)];
  const events = observation();
  const rows = processRows(events);
  for (const size of [0, 1, 2, 3, 120, 239, 240, 241]) {
    const prefix = events.slice(0, 5 + size);
    const counts = { queries: Math.ceil(size / 2), pairs: Math.floor(size / 2) };
    assert.deepEqual(verifyObservation(runs, prefix, true), counts);
    assert.deepEqual(verifyObservation(runs, prefix, true, rows.slice(0, size)), counts);
    assert.throws(() => verifyObservation(runs, prefix, true, rows.slice(0, size === 0 ? 1 : size - 1)));
  }
  assert.deepEqual(verifyObservation(runs, [], true, []), { queries: 0, pairs: 0 });
  assert.throws(() => verifyObservation(runs, [], true, rows));
});

test('process counters are matched to V8 before grouping, including the last unpaired query', () => {
  const events = observation();
  // Leave both heaps unchanged in the first two pairs, despite RSS dropping.
  events[8].idle = structuredClone(events[7].after);
  const rows = processRows(events);
  rows[2].os.footprintKiB += 10;
  const runs = [run(1), run(2), run(3)];
  const plain = verifyObservation(runs, events);
  const { system, ...report } = verifyObservation(runs, events, false, rows);
  assert.deepEqual(report, plain);
  assert.equal(system.pageins, 240);
  assert.deepEqual(system.windows.map((w) => w.count), [20, 20, 20, 20, 20, 19]);
  assert.equal(system.windows[0].afterResidentKiB, 1010.5);
  assert.equal(system.windows[5].idleResidentKiB, 1010);
  assert.equal(system.allPairs.residentDrops, 120);
  assert.equal(system.allPairs.dropsWithoutFootprintDrop, 119);
  assert.equal(system.allPairs.dropsWithoutHeapDrop, 2);
  assert.equal(system.allPairs.dropsWithoutEitherDrop, 1);
  assert.equal(system.windows[0].dropsWithoutHeapDrop, 1);
  assert.equal(system.windows[0].dropsWithoutEitherDrop, 0);
  assert.equal(system.allPairs.idlePageins, 120);
  assert.equal(system.allPairs.medianDelta.residentKiB, -100);
  assert.equal(system.allPairs.medianDelta.footprintKiB, 0);
  // There is no idle sample at minute 120, but its counters must still be checked.
  const changed = structuredClone(rows);
  changed.at(-1).os.residentKiB++;
  const again = verifyObservation(runs, events, false, changed).system;
  assert.deepEqual(again.windows, system.windows);
  assert.notEqual(again.sha256, system.sha256);
});

test('a median of within-pair changes differs from a difference of unpaired medians', () => {
  const events = observation();
  const rows = processRows(events);
  for (let i = 0; i < 120; i++) {
    rows[2 * i].os.residentKiB = [100, 400, 500][i % 3];
    rows[2 * i + 1].os.residentKiB = [200, 300, 600][i % 3];
  }
  const { allPairs } = verifyObservation([run(1), run(2), run(3)], events, false, rows).system;
  assert.equal(allPairs.idleResidentKiB - allPairs.afterResidentKiB, -100);
  assert.equal(allPairs.medianDelta.residentKiB, 100);
});

test('process observations reject dropped, extra, invalid, reversed and unrelated rows', () => {
  const events = observation();
  const rows = processRows(events);
  const check = (input) => verifyObservation([run(1), run(2), run(3)], events, false, input);
  const idle = rows[1];
  for (const bad of [
    null, [], rows.slice(0, -1), rows.toSpliced(2, 1), rows.concat(idle),
    rows.with(0, rows[2]), rows.with(4, rows[5]), rows.with(0, { ...rows[0], gapSeconds: 30 }),
    rows.with(1, { ...idle, gapSeconds: 24 }), rows.with(1, { ...idle, gapSeconds: 36 }),
    rows.with(1, { ...idle, extra: 'unexpected' }),
    ...[{ residentKiB: 0 }, { footprintKiB: -1 }, { pageins: 99 }, { pageins: 1.5 },
      { pageins: '101' }, { other: 'unexpected' }].map((patch) => rows.with(1, { ...idle, os: { ...idle.os, ...patch } })),
  ]) assert.throws(() => check(bad));
});

test('an OS idle sample must finish before the next query even when the heap interval fits', () => {
  const events = observation();
  events[5].elapsedMs = 25000;
  const rows = processRows(events);
  rows[1].gapSeconds = 35;
  const runs = [run(1), run(2), run(3)];
  assert.throws(() => verifyObservation(runs, events, false, rows));
  assert.throws(() => verifyObservation(runs, events.slice(0, 7), true, rows.slice(0, 2)));
  rows[1].gapSeconds = 34.999;
  assert.equal(verifyObservation(runs, events, false, rows).pairs, 120);
});

test('paired CLI preserves the warning and never exports host counters or malformed diagnostic text', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'verify-system-'));
  const trace = join(dir.path, 'system.jsonl');
  const log = join(dir.path, 'events.log');
  const events = observation();
  const rows = processRows(events);
  const lines = (list) => list.map((r) => JSON.stringify(r)).join('\n') + '\n';
  const check = () => checkLogs('--observe', log, trace);
  writeFileSync(log, lines(events.slice(0, 8)));
  writeFileSync(trace, lines(rows.slice(0, 3)));
  const partial = check();
  assert.equal(partial.status, 2);
  assert.equal(partial.stdout, '');
  writeFileSync(log, lines(events));
  assert.equal(check().status, 1);
  writeFileSync(trace, lines(rows));
  const first = check();
  assert.equal(first.status, 3);
  assert.deepEqual(JSON.parse(first.stdout).review, [{ run: 1, metric: 'rssKiB' }]);
  for (const row of rows) row.os.vm = { Swapins: 1234567 };
  writeFileSync(trace, lines(rows));
  assert.equal(check().stdout, first.stdout);
  for (const file of [trace, log]) {
    const contents = readFileSync(file, 'utf8');
    writeFileSync(file, contents + 'not an event, sensitive detail\n');
    const bad = check();
    assert.equal(bad.status, 1);
    assert.equal(bad.stdout, '');
    assert.doesNotMatch(bad.stderr, /sensitive detail/);
    writeFileSync(file, contents);
  }
});

test('replay the recorded two-hour observation and keep every primary warning', () => {
  const primary = JSON.parse(readFileSync(new URL('./node-soak.json', import.meta.url)));
  const file = fileURLToPath(new URL('./node-observation.json', import.meta.url));
  const result = spawnSync(process.execPath,
    [fileURLToPath(new URL('./observation.mjs', import.meta.url)), '--replay', file], { encoding: 'utf8' });
  assert.equal(result.status, 3, result.stderr);
  const { events, readings, summary } = JSON.parse(readFileSync(file, 'utf8'));
  const report = JSON.parse(result.stdout);
  assert.deepEqual(report, summary);
  assert.deepEqual(report.review.filter((p) => p.run !== 'observe'), primary.summary.review);
  assert.deepEqual(report.windows.map((w) => w.count), [20, 20, 20, 20, 20, 19]);
  assert.deepEqual(report.system.windows.map((w) => w.count), [20, 20, 20, 20, 20, 19]);
  assert.equal(report.system.allPairs.count, 120);
  assert.equal(events.filter((e) => e.event === 'observe').length, 121);
  assert.equal(readings.length, 241);
  assert.equal(readings.at(-1).minute, 120);
  assert.ok(readings.every((row) => !Object.hasOwn(row.os, 'vm')));
});

function archiveFiles(dir) {
  const log = join(dir, 'events.log');
  const trace = join(dir, 'system.jsonl');
  const file = join(dir, 'observation.json');
  const cli = (...args) => spawnSync(process.execPath,
    [fileURLToPath(new URL('./observation.mjs', import.meta.url)), ...args], { encoding: 'utf8' });
  const save = (events, rows) => {
    for (const [path, values] of [[log, events], [trace, rows]]) {
      writeFileSync(path, values.map((v) => JSON.stringify(v)).join('\n') + '\n');
    }
    return cli('--save', log, trace, file);
  };
  return { file, save, replay: () => cli('--replay', file) };
}

test('save and replay keep every process sample and the original warning, excluding machine data', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'archive-'));
  const { file, save, replay } = archiveFiles(dir.path);
  const events = observation();
  const readings = processRows(events);
  const rows = structuredClone(readings);
  for (const row of rows) row.os.vm = { private: 'host readings' };
  const saved = save(events, rows);
  assert.equal(saved.status, 3);
  const source = readFileSync(file, 'utf8');
  const primary = JSON.parse(readFileSync(new URL('./node-soak.json', import.meta.url)));
  const summary = verifyObservation(primary.runs, events, false, readings);
  assert.deepEqual(JSON.parse(source), { revision: primary.revision, database: primary.database,
    primarySha256: primary.sha256, events, readings, summary });
  assert.deepEqual(summary.review, [{ run: 1, metric: 'rssKiB' }]);
  assert.deepEqual(JSON.parse(saved.stdout), summary);
  const result = replay();
  assert.equal(result.status, 3);
  assert.equal(result.stdout, saved.stdout);
  assert.equal(save(events, rows.slice().reverse()).status, 1);
  assert.equal(save(observation(), readings).status, 1);
  assert.equal(readFileSync(file, 'utf8'), source);
});

test('save refuses partial, mismatched, malformed and short observations without creating a file', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'archive-'));
  const { file, save } = archiveFiles(dir.path);
  const events = observation();
  const readings = processRows(events);
  for (const [log, trace, status] of [
    [events.slice(0, 8), readings.slice(0, 3), 2],
    [events.slice(0, -1), readings, 2],
    [events, readings.slice(0, -1), 1],
    [events.with(0, { ...events[0], mode: '--observe-smoke' }), readings, 1],
    [events.with(5, { ...events[5], note: 'private detail' }), readings, 1],
    [events, readings.with(1, { ...readings[1], note: 'private detail' }), 1],
  ]) {
    const result = save(log, trace);
    assert.equal(result.status, status);
    assert.equal(result.stdout, '');
    assert.doesNotMatch(result.stderr, /private detail/);
    assert.throws(() => readFileSync(file), { code: 'ENOENT' });
  }
});

test('replay checks the source, both digests, all fields, and recomputed warnings and windows', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'archive-'));
  const { file, save, replay } = archiveFiles(dir.path);
  const events = observation();
  assert.equal(save(events, processRows(events)).status, 3);
  const source = readFileSync(file, 'utf8');
  for (const change of [
    (r) => { r.primarySha256 = '0'.repeat(64); },
    (r) => { r.revision = 'other'; },
    (r) => { r.events[5].timings.dashboard++; },
    (r) => { r.readings.at(-1).os.residentKiB++; },
    (r) => { r.readings[0].os.vm = 'private detail'; },
    (r) => { r.note = 'private detail'; },
    (r) => { delete r.readings; },
    (r) => { r.events.pop(); },
    (r) => { r.summary.review = []; },
    (r) => { r.summary.system.windows[1].medianDelta.mainHeapBytes++; },
  ]) {
    const record = JSON.parse(source);
    change(record);
    writeFileSync(file, JSON.stringify(record));
    const bad = replay();
    assert.equal(bad.status, 1);
    assert.equal(bad.stdout, '');
    assert.doesNotMatch(bad.stderr, /private detail/);
  }
});

const buildSha256 = createHash('sha256').update('synthetic Next.js build').digest('hex');

function pairedArchive(dir, legacy = false) {
  const file = join(dir, 'paired.json');
  const revision = JSON.parse(readFileSync(new URL('./node-latency-fa7d3099.json', import.meta.url))).revision;
  writeFileSync(join(dir, 'app-revision.txt'), revision + '\n');
  if (!legacy) writeFileSync(join(dir, 'build.sha256'), buildSha256 + '\n');
  const cli = (...args) => spawnSync(process.execPath,
    [fileURLToPath(new URL('./paired-soak.mjs', import.meta.url)), ...args], { encoding: 'utf8' });
  return {
    file, revision,
    save: () => cli('--save', dir, file),
    replay: () => cli('--replay', file),
  };
}

function writeCompletedTraces(dir, withStarts = true) {
  for (const i of [1, 2, 3]) {
    const events = run(i);
    if (i === 3) for (const point of events.filter((e) => e.event === 'soak')) point.connections += point.minute;
    writeTraceRun(dir, i, events);
    writePairs(dir, i, processPairs(events));
    const folder = join(dir, 'soak-' + i);
    if (withStarts) writeFileSync(join(folder, 'started.txt'), '2026-12-23T0' + (i * 3 - 3) + ':00:00.000001Z\n');
    writeFileSync(join(folder, 'finished.txt'), '2026-12-23T0' + (i * 3 - 1) + ':01:00.000001\n');
  }
}

test('the original launcher must identify one build without archiving the local audit log', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'paired-'));
  const { file, save, replay } = pairedArchive(dir.path, true);
  writeCompletedTraces(dir.path);
  assert.equal(save().status, 1);
  const audit = join(dir.path, 'audit.sha256');
  const entry = buildSha256 + '  build/BUILD_ID\n';
  for (const bad of ['invalid  build/BUILD_ID\n', entry.repeat(2), entry.replace('build/', 'other/')]) {
    writeFileSync(audit, bad);
    assert.equal(save().status, 1);
  }
  writeFileSync(audit, entry + 'b'.repeat(64) + '  local-only\n');
  assert.equal(save().status, 3);
  const source = readFileSync(file, 'utf8');
  assert.equal(JSON.parse(source).buildSha256, buildSha256);
  assert.doesNotMatch(source, /local-only|BUILD_ID/);
  assert.equal(replay().status, 3);
});

test('a conflicting or malformed build marker cannot fall back to another source', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'paired-'));
  const { file, save } = pairedArchive(dir.path);
  writeCompletedTraces(dir.path);
  writeFileSync(join(dir.path, 'audit.sha256'), buildSha256 + '  build/BUILD_ID\n');
  for (const value of ['', 'b'.repeat(64), buildSha256 + '\nprivate-detail']) {
    writeFileSync(join(dir.path, 'build.sha256'), value);
    const result = save();
    assert.equal(result.status, 1);
    assert.doesNotMatch(result.stderr, /private-detail/);
    assert.throws(() => readFileSync(file), { code: 'ENOENT' });
  }
});

test('paired archive requires the correct build, all readings and three successful exits', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'paired-'));
  const { file, save } = pairedArchive(dir.path);
  writeTraceRun(dir.path, 1, run(1).slice(0, 7));
  writePairs(dir.path, 1, processPairs(run(1)).slice(0, 1));
  const partial = save();
  assert.equal(partial.status, 2);
  assert.equal(partial.stdout, '');
  assert.match(partial.stderr, /2\/121.*1\/120/);
  assert.throws(() => readFileSync(file), { code: 'ENOENT' });
  writeCompletedTraces(dir.path);
  const rows = processPairs(run(1));
  for (const change of [
    () => writeFileSync(join(dir.path, 'app-revision.txt'), '0'.repeat(40)),
    () => writeFileSync(join(dir.path, 'soak-1', 'finished.txt'), ''),
    () => writeFileSync(join(dir.path, 'soak-1', 'finished.txt'), '7'),
    () => writePairs(dir.path, 1, rows.slice(1)),
    () => writePairs(dir.path, 1, rows.with(1, { ...rows[1], path: 'do-not-print' })),
  ]) {
    pairedArchive(dir.path);
    writeCompletedTraces(dir.path);
    change();
    const result = save();
    assert.equal(result.status, 1);
    assert.equal(result.stdout, '');
    assert.doesNotMatch(result.stderr, /do-not-print/);
    assert.throws(() => readFileSync(file), { code: 'ENOENT' });
  }
});

test('reject impossible UTC dates, short runs and overlapping intervals before saving', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'paired-'));
  const { file, save } = pairedArchive(dir.path);
  for (const [name, time] of [
    ['started', '2026-12-23T02:01:00.000000Z'], // One microsecond before the first exit.
    ['started', '2026-12-23T03:00:58.618002Z'], // One microsecond short of 2h + 1200 + 30 + 152 ms.
    ['started', '2026-12-23T06:00:00Z'],
    ['finished', '2026-12-23T02:01:00.000001'],
  ]) {
    writeCompletedTraces(dir.path);
    writeFileSync(join(dir.path, 'soak-2', name + '.txt'), time);
    const result = save();
    assert.equal(result.status, 1, time);
    assert.equal(result.stdout, '');
    assert.throws(() => readFileSync(file), { code: 'ENOENT' });
  }
  // Normalizing either date would leave the last interval long enough and disjoint.
  for (const time of ['2027-02-30T05:01:00', '2026-12-23T24:00:00Z']) {
    writeCompletedTraces(dir.path);
    writeFileSync(join(dir.path, 'soak-3', 'finished.txt'), time);
    assert.equal(save().status, 1, time);
    assert.throws(() => readFileSync(file), { code: 'ENOENT' });
  }
  writeCompletedTraces(dir.path);
  writeFileSync(join(dir.path, 'soak-2', 'started.txt'), '2026-12-23T02:01:00.000001Z');
  assert.equal(save().status, 3);
  assert.doesNotMatch(readFileSync(file, 'utf8'), /2026-12-23T/);
});

test('a missing start in a timed series cannot fall back to finish-only verification', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'paired-'));
  const { file, save } = pairedArchive(dir.path);
  writeCompletedTraces(dir.path, false);
  for (const [round, time] of [[1, '00:00:00'], [3, '06:00:00']]) {
    writeFileSync(join(dir.path, 'soak-' + round, 'started.txt'), '2026-12-23T' + time);
    assert.equal(save().status, 1);
    assert.throws(() => readFileSync(file), { code: 'ENOENT' });
  }
});

test('older finish-only logs still require room for each complete measurement', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'paired-'));
  const { save } = pairedArchive(dir.path);
  writeCompletedTraces(dir.path, false);
  writeFileSync(join(dir.path, 'soak-2', 'finished.txt'), '2026-12-23T04:01:00Z');
  assert.equal(save().status, 1);
  writeCompletedTraces(dir.path, false);
  assert.equal(save().status, 3);
});

test('paired archive replays all readings, keeps both alerts and refuses overwrites', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'paired-'));
  const { file, revision, save, replay } = pairedArchive(dir.path);
  writeCompletedTraces(dir.path);
  const result = save();
  assert.equal(result.status, 3, result.stderr);
  const source = readFileSync(file, 'utf8');
  assert.ok(!source.includes(dir.path));
  const record = JSON.parse(source);
  assert.equal(record.revision, revision);
  assert.equal(record.runs.flat().filter((e) => e.event === 'soak').length, 363);
  assert.equal(record.traces.flat().length, 360);
  assert.deepEqual(record.summary.previous.review, [{ run: 1, metric: 'rssKiB' }]);
  assert.deepEqual(record.summary.review, [{ run: 3, metric: 'connections' }]);
  assert.deepEqual(record.summary, JSON.parse(checkLogs('--paired', dir.path).stdout));
  const second = replay();
  assert.equal(second.status, 3);
  assert.equal(second.stdout, result.stdout);
  assert.equal(save().status, 1);
  assert.equal(readFileSync(file, 'utf8'), source);
});

test('paired archive detects raw changes even when medians and totals are unchanged', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'paired-'));
  const { file, save, replay } = pairedArchive(dir.path);
  writeCompletedTraces(dir.path);
  assert.equal(save().status, 3);
  const source = readFileSync(file, 'utf8');
  for (const change of [
    (r) => { r.revision = 'other'; },
    (r) => { r.latencySha256 = '0'.repeat(64); },
    (r) => { r.buildSha256 = 'b'.repeat(64); },
    (r) => { r.runs[1][8].timings.dashboard++; },
    (r) => { r.traces[1][9].idle.footprintKiB++; },
    (r) => { r.summary.previous.review = []; },
    (r) => { r.summary.review = []; },
    (r) => { r.summary.process[2].windows[1].idleResidentKiB++; },
    (r) => { r.summary.matched.current[0].rssAndIdleFootprintRising++; },
    (r) => { r.summary.matched.previous[1].rssKiB.medianChange++; },
    (r) => { r.traces[0].pop(); },
    (r) => { r.runs[0].pop(); },
    (r) => { r.traces.pop(); },
    (r) => { r.note = 'do-not-print'; },
  ]) {
    const record = JSON.parse(source);
    change(record);
    writeFileSync(file, JSON.stringify(record));
    const result = replay();
    assert.equal(result.status, 1);
    assert.equal(result.stdout, '');
    assert.doesNotMatch(result.stderr, /do-not-print/);
  }
});

function pairedControl(dir, stable = false) {
  const base = pairedArchive(dir);
  writeCompletedTraces(dir);
  if (stable) writeTraceRun(dir, 3, run(3));
  assert.equal(base.save().status, 3);
  const folder = join(dir, 'observe');
  mkdirSync(folder);
  const output = join(dir, 'control.json');
  const log = join(dir, 'observe.log');
  const trace = join(folder, 'system.jsonl');
  const write = (events, rows = processRows(events)) => {
    for (const [file, data] of [[log, events], [trace, rows]]) {
      writeFileSync(file, data.map((row) => JSON.stringify(row)).join('\n') + '\n');
    }
  };
  write(observation());
  writeFileSync(join(folder, 'started.txt'), '2026-12-24T00:00:00Z');
  const cli = (...args) => spawnSync(process.execPath,
    [fileURLToPath(new URL('./observation.mjs', import.meta.url)), ...args], { encoding: 'utf8' });
  return { base, output, write, log, trace, cli,
    finish: (time = '2026-12-24T02:00:30Z') => writeFileSync(join(folder, 'finished.txt'), time),
    save: () => cli('--paired', base.file, '--save', dir, output),
    replay: () => cli('--paired', base.file, '--replay', output) };
}

test('validate a one-minute smoke run against the measured build without saving it as a control', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'smoke-'));
  const { base, cli, output } = pairedControl(dir.path);
  const name = 'observe-smoke';
  const folder = join(dir.path, name);
  mkdirSync(folder);
  const check = () => cli('--paired', base.file, '--check-smoke', dir.path);
  const rows = observation().slice(0, 8);
  rows[0].mode = '--observe-smoke';
  rows.push({ event: 'complete', mode: '--observe-smoke' });
  const log = join(dir.path, name + '.log');
  const trace = join(folder, 'system.jsonl');
  const lines = (values) => values.map((r) => JSON.stringify(r)).join('\n') + '\n';
  const finish = (time) => writeFileSync(join(folder, 'finished.txt'), time);
  writeFileSync(log, lines(rows));
  writeFileSync(trace, lines(processRows(rows)));
  writeFileSync(join(folder, 'started.txt'), '2026-12-23T12:00:00Z');
  assert.equal(check().status, 1);
  finish('2026-12-23T12:01:00Z');
  assert.equal(check().status, 1);
  finish('2026-12-23T12:01:30Z');
  const result = check();
  assert.equal(result.status, 0, result.stderr);
  assert.deepEqual(JSON.parse(result.stdout), { mode: '--observe-smoke', queries: 2, pairs: 1 });
  assert.throws(() => readFileSync(output), { code: 'ENOENT' });
  for (const bad of [rows.slice(0, -1), observation(), rows.with(5, { ...rows[5], minute: 1 }),
    rows.with(0, { ...rows[0], fixture: 'private-detail' })]) {
    writeFileSync(log, lines(bad));
    const invalid = check();
    assert.equal(invalid.status, 1);
    assert.doesNotMatch(invalid.stderr, /private-detail/);
  }
  writeFileSync(log, lines(rows));
  writeFileSync(trace, lines(processRows(rows).slice(0, 2)));
  assert.equal(check().status, 1);
  writeFileSync(trace, lines(processRows(rows)));
  writeFileSync(join(dir.path, 'build.sha256'), 'b'.repeat(64));
  assert.equal(check().status, 1);
});

test('reject a different Next.js build even when the Git revision is unchanged', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'observe-'));
  const { output, finish, save } = pairedControl(dir.path);
  finish();
  writeFileSync(join(dir.path, 'build.sha256'), 'c'.repeat(64));
  assert.equal(save().status, 1);
  assert.throws(() => readFileSync(output), { code: 'ENOENT' });
});

test('a new passive control must bind to the verified paired archive and keep both alerts', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'observe-'));
  const { base, output, finish, save, replay, cli } = pairedControl(dir.path);
  finish();
  const result = save();
  assert.equal(result.status, 3, result.stderr);
  const control = JSON.parse(readFileSync(output, 'utf8'));
  assert.equal(control.revision, base.revision);
  assert.equal(control.buildSha256, buildSha256);
  assert.equal(control.primarySha256, JSON.parse(readFileSync(base.file)).sha256);
  assert.deepEqual(control.summary.review, [{ run: 3, metric: 'connections' }]);
  assert.deepEqual(control.summary.previous.review, [{ run: 1, metric: 'rssKiB' }]);
  assert.equal(replay().stdout, result.stdout);
  assert.equal(cli('--replay', output).status, 1);
  assert.equal(save().status, 1);
  writeFileSync(output, JSON.stringify({ ...control, buildSha256: 'd'.repeat(64) }));
  assert.equal(replay().status, 1);
  writeFileSync(output, JSON.stringify(control));
  const altered = JSON.parse(readFileSync(base.file));
  altered.traces[1][0].after.footprintKiB++;
  writeFileSync(base.file, JSON.stringify(altered));
  assert.equal(replay().status, 1);
});

test('the legacy save path refuses measurements marked with the new revision', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'observe-'));
  const { log, trace, output, finish, cli } = pairedControl(dir.path);
  finish();
  assert.equal(cli('--save', log, trace, output).status, 1);
  assert.throws(() => readFileSync(output), { code: 'ENOENT' });
});

test('reject unfinished, mislabeled and previously recorded passive controls', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'observe-'));
  const { output, finish, save, write } = pairedControl(dir.path);
  assert.equal(save().status, 1);
  finish('2026-12-24T01:59:59Z');
  assert.equal(save().status, 1);
  finish();
  const legacy = JSON.parse(readFileSync(new URL('./node-observation.json', import.meta.url)));
  write(legacy.events, legacy.readings);
  assert.equal(save().status, 1);
  write(observation());
  writeFileSync(join(dir.path, 'app-revision.txt'), legacy.revision);
  assert.equal(save().status, 1);
  assert.throws(() => readFileSync(output), { code: 'ENOENT' });
});

test('a stable new build and control cannot clear an earlier alert or archive partial observations', () => {
  using dir = mkdtempDisposableSync(join(tmpdir(), 'observe-'));
  const { output, write, finish, save, replay } = pairedControl(dir.path, true);
  const events = observation();
  write(events.slice(0, 8));
  assert.equal(save().status, 2);
  assert.throws(() => readFileSync(output), { code: 'ENOENT' });
  write(events);
  finish();
  const result = save();
  assert.equal(result.status, 3);
  assert.deepEqual(JSON.parse(result.stdout).review, []);
  assert.deepEqual(JSON.parse(result.stdout).previous.review, [{ run: 1, metric: 'rssKiB' }]);
  assert.equal(replay().status, 3);
});
