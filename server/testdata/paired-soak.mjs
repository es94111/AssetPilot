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

// The original three runs predate sample_darwin.py. Read only the BUILD_ID
// entry from their local checksum manifest. Never follow paths from it.
function measuredBuild(folder) {
  const marker = join(folder, 'build.sha256');
  const manifest = join(folder, 'audit.sha256');
  const id = lstatSync(marker, { throwIfNoEntry: false }) ? readFile(marker).trim() : undefined;
  if (!lstatSync(manifest, { throwIfNoEntry: false })) return id;
  const suffix = '  build/BUILD_ID';
  const matches = readFile(manifest).split(/\r?\n/).filter((line) => line.endsWith(suffix));
  if (matches.length !== 1) throw new Error('Expected one BUILD_ID entry');
  const legacy = matches[0].slice(0, -suffix.length);
  if (id !== undefined && id !== legacy) throw new Error('Inconsistent build markers');
  return legacy;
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

function record({ fixture, ...metadata }, buildSha256, runs, traces, summary) {
  if (!isDeepStrictEqual(fixture, summary.fixture)) throw new Error('Different latency fixture');
  if (typeof buildSha256 !== 'string' || !/^[0-9a-f]{64}$/.test(buildSha256)) throw new Error('Missing build ID digest');
  return { ...metadata, buildSha256, sha256: digest({ buildSha256, runs, traces }), runs, traces, summary };
}

export function readPairedArchive(file) {
  const saved = JSON.parse(readFile(file));
  const { buildSha256, runs, traces } = saved;
  const { summary } = verifyPaired(runs, traces);
  if (!isDeepStrictEqual(saved, record(reference(), buildSha256, runs, traces, summary))) throw new Error('Archive mismatch');
  return saved;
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

export function runInterval(folder, events, timed = true) {
  const end = timestamp(join(folder, 'finished.txt'));
  // Startup, warmup and the timed loop run serially. Setup and cleanup
  // add more time, so this is a lower bound even for older finish-only logs.
  const warmup = events.slice(2, 5).reduce((sum, e) => sum + e.ms, 0);
  const duration = events[1].startupMs + warmup + events.at(-2).elapsedMs;
  const latestStart = end - BigInt(Math.ceil(duration * 1000));
  const start = timed ? timestamp(join(folder, 'started.txt')) : latestStart;
  if (start > latestStart) throw new Error('Short run');
  return { start, end };
}

function checkIntervals(input, runs) {
  const folders = runs.map((_, i) => join(input, 'soak-' + (i + 1)));
  // Only a wholly legacy series can use the finish-only lower bound.
  const timed = folders.some((dir) => lstatSync(join(dir, 'started.txt'), { throwIfNoEntry: false }));
  const intervals = [];
  for (const [i, events] of runs.entries()) {
    const { start, end } = runInterval(folders[i], events, timed);
    if (intervals.some((r) => start < r.end && end > r.start)) {
      throw new Error('Overlapping runs');
    }
    intervals.push({ start, end });
  }
}

function main(args) {
  const [mode, input, output] = args;
  if (mode === '--replay' && args.length === 2) return printReport(readPairedArchive(input).summary);
  if (mode !== '--save' || args.length !== 3) throw new Error('Invalid arguments');
  const ref = reference();
  const { runs, traces, summary, progress } = readPairedDirectory(input);
  if (readFile(join(input, 'app-revision.txt')).trim() !== ref.revision) throw new Error('Wrong build');
  if (progress) return printProgress(progress);
  checkIntervals(input, runs);
  const snapshot = record(ref, measuredBuild(input), runs, traces, summary);
  writeFileSync(output, encode(snapshot), { flag: 'wx', mode: 0o600 });
  printReport(readPairedArchive(output).summary);
}

if (import.meta.main) {
  try {
    main(process.argv.slice(2));
  } catch {
    console.error('Invalid paired measurements or file error. Use --save <directory> <new-file> or --replay <file>');
    process.exitCode = 1;
  }
}
