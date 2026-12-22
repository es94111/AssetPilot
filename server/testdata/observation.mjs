// Offline only. Never include machine-wide counters, raw diagnostics or paths.
import { readFileSync, writeFileSync } from 'node:fs';
import { isDeepStrictEqual } from 'node:util';
import { processReadings } from './benchmark/process.mjs';
import { readTrace, verifyObservation, verifyReference } from './verify-soak.mjs';

function record(primary, events, rows, partial) {
  if (!Array.isArray(events) || !Array.isArray(rows)) throw new Error('Expected both traces');
  const summary = verifyObservation(primary.runs, events, partial, rows);
  if (!summary.review) return { summary };
  // Use the same projection used for the process digest, including minute 120.
  const readings = processReadings(rows, summary.queries + summary.pairs);
  return { revision: primary.revision, database: primary.database,
    primarySha256: primary.sha256, events, readings, summary };
}

function replay(primary, path) {
  const saved = JSON.parse(readFileSync(path, 'utf8'));
  const actual = record(primary, saved.events, saved.readings, false);
  if (!isDeepStrictEqual(saved, actual)) throw new Error('Observation differs from its reference');
  return actual.summary;
}

// One line per sample keeps changes reviewable alongside node-control.json.
function encode({ events, readings, summary, ...metadata }) {
  const lines = (values) => values.map((v) => '    ' + JSON.stringify(v)).join(',\n');
  return JSON.stringify(metadata, null, 2).slice(0, -2) +
    ',\n  "events": [\n' + lines(events) + '\n  ],\n  "readings": [\n' + lines(readings) +
    '\n  ],\n  "summary": ' + JSON.stringify(summary, null, 2).replaceAll('\n', '\n  ') + '\n}\n';
}

function run(args) {
  const primary = JSON.parse(readFileSync(new URL('./node-soak.json', import.meta.url), 'utf8'));
  verifyReference(primary);
  if (args[0] === '--replay' && args.length === 2) return replay(primary, args[1]);
  if (args[0] !== '--save' || args.length !== 4) throw new Error('Invalid arguments');
  const result = record(primary, readTrace(args[1]), readTrace(args[2]), true);
  if (!result.summary.review) return result.summary;
  writeFileSync(args[3], encode(result), { flag: 'wx', mode: 0o600 });
  return replay(primary, args[3]);
}

try {
  const report = run(process.argv.slice(2));
  if (report.review) {
    console.log(JSON.stringify(report, null, 2));
    if (report.review.length) process.exitCode = 3;
  } else {
    console.error('Incomplete observation: ' + report.queries + '/121 queries, ' + report.pairs + '/120 pairs');
    process.exitCode = 2;
  }
} catch {
  console.error('Invalid observation or file error. Use --save <events> <process> <new-file> or --replay <file>');
  process.exitCode = 1;
}
