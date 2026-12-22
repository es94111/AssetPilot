// Only the validated benchmark events and process counters enter the archive.
// The original logs, machine name, diagnostic output and file paths stay local.
import { createHash } from 'node:crypto';
import { lstatSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { isDeepStrictEqual } from 'node:util';
import { summarize } from './benchmark/summary.mjs';
import { printProgress, printReport, readPairedDirectory, verifyPaired } from './verify-soak.mjs';

const digest = (value) => createHash('sha256').update(JSON.stringify(value)).digest('hex');

function readFile(path) {
  if (!lstatSync(path).isFile()) throw new Error('Expected a regular file');
  return readFileSync(path, 'utf8');
}

function reference() {
  const file = new URL('./node-latency-fa7d3099.json', import.meta.url);
  const { revision, database, runs, summary, sha256 } = JSON.parse(readFile(file));
  if (revision !== 'fa7d3099d4bd0b91e44a1d2a811d6c83c28c3c03' || database !== 'PostgreSQL 17' ||
      !isDeepStrictEqual(summarize(runs), summary) || sha256 !== digest(runs)) {
    throw new Error('Invalid latency reference');
  }
  return { revision, database, latencySha256: sha256, fixture: { ...summary.fixture, mode: '--soak' } };
}

function record({ fixture, ...metadata }, runs, traces, summary) {
  if (!isDeepStrictEqual(fixture, summary.fixture)) throw new Error('Different latency fixture');
  return { ...metadata, sha256: digest({ runs, traces }), runs, traces, summary };
}

function replay(ref, file) {
  const saved = JSON.parse(readFile(file));
  const { runs, traces } = saved;
  const { summary } = verifyPaired(runs, traces);
  if (!isDeepStrictEqual(saved, record(ref, runs, traces, summary))) throw new Error('Archive mismatch');
  return summary;
}

// Keep each reading on a separate line, as in the original two-hour runs.
function encode({ runs, traces, summary, ...metadata }) {
  const series = (sets) => sets.map((rows) =>
    '    [\n' + rows.map((row) => '      ' + JSON.stringify(row)).join(',\n') + '\n    ]').join(',\n');
  return JSON.stringify(metadata, null, 2).slice(0, -2) +
    ',\n  "runs": [\n' + series(runs) + '\n  ],\n  "traces": [\n' + series(traces) +
    '\n  ],\n  "summary": ' + JSON.stringify(summary, null, 2).replaceAll('\n', '\n  ') + '\n}\n';
}

// The original launcher wrote UTC without a suffix. Do not let the host
// timezone, Date.parse rollover or millisecond truncation change these times.
function timestamp(path) {
  const match = /^(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)(?:\.(\d{1,6}))?Z?$/.exec(readFile(path).trim());
  if (!match) throw new Error('Invalid run timestamp');
  const date = new Date(match[1] + 'Z');
  if (date.toISOString().slice(0, 19) !== match[1]) throw new Error('Invalid UTC date');
  return BigInt(date.getTime()) * 1000n + BigInt((match[2] ?? '').padEnd(6, '0'));
}

function checkIntervals(input, runs) {
  const folders = runs.map((_, i) => join(input, 'soak-' + (i + 1)));
  // Only a wholly legacy series can use the finish-only lower bound.
  const timed = folders.some((dir) => lstatSync(join(dir, 'started.txt'), { throwIfNoEntry: false }));
  const intervals = [];
  for (const [i, events] of runs.entries()) {
    const end = timestamp(join(folders[i], 'finished.txt'));
    // Startup, warmup and the timed loop run serially. Setup and cleanup
    // add more time, so this is a lower bound even for older finish-only logs.
    const warmup = events.slice(2, 5).reduce((sum, e) => sum + e.ms, 0);
    const duration = events[1].startupMs + warmup + events.at(-2).elapsedMs;
    const latestStart = end - BigInt(Math.ceil(duration * 1000));
    const start = timed ? timestamp(join(folders[i], 'started.txt')) : latestStart;
    if (start > latestStart || intervals.some((r) => start < r.end && end > r.start)) {
      throw new Error('Short or overlapping runs');
    }
    intervals.push({ start, end });
  }
}

function main(args) {
  const ref = reference();
  const [mode, input, output] = args;
  if (mode === '--replay' && args.length === 2) return printReport(replay(ref, input));
  if (mode !== '--save' || args.length !== 3) throw new Error('Invalid arguments');
  const { runs, traces, summary, progress } = readPairedDirectory(input);
  if (readFile(join(input, 'app-revision.txt')).trim() !== ref.revision) throw new Error('Wrong build');
  if (progress) return printProgress(progress);
  checkIntervals(input, runs);
  const snapshot = record(ref, runs, traces, summary);
  writeFileSync(output, encode(snapshot), { flag: 'wx', mode: 0o600 });
  printReport(replay(ref, output));
}

try {
  main(process.argv.slice(2));
} catch {
  console.error('Invalid paired measurements or file error. Use --save <directory> <new-file> or --replay <file>');
  process.exitCode = 1;
}
