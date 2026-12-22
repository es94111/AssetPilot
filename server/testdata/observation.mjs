// Offline only. Never include machine-wide counters, raw diagnostics or paths.
import { lstatSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { isDeepStrictEqual } from 'node:util';
import { readPairedArchive, runInterval } from './paired-soak.mjs';
import { processReadings } from './benchmark/process.mjs';
import { readTrace, verifyObservation, verifyObservationSmoke, verifyReference } from './verify-soak.mjs';

function record(primary, events, rows, partial) {
  if (!Array.isArray(events) || !Array.isArray(rows)) throw new Error('Expected both traces');
  const summary = verifyObservation(primary.runs, events, partial, rows);
  if (!summary.review) return { summary };
  if (primary.traces) {
    // The two builds share a fixture. Do not allow the old control to be
    // relabeled by changing a revision file or its startup measurements.
    const old = JSON.parse(readFileSync(new URL('./node-observation.json', import.meta.url)));
    const times = (rows) => rows.filter((row) => row.event === 'observe').map((row) => row.elapsedMs);
    if (isDeepStrictEqual(times(old.events), times(events))) throw new Error('Reused control');
    summary.previous = primary.summary.previous;
  }
  // Use the same projection used for the process digest, including minute 120.
  const readings = processReadings(rows, summary.queries + summary.pairs);
  return { revision: primary.revision, database: primary.database,
    ...(primary.traces ? { buildSha256: primary.buildSha256 } : {}),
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
  const paired = args[0] === '--paired';
  let primary;
  if (paired) {
    if (args.length < 4) throw new Error('Expected a paired archive');
    primary = readPairedArchive(args[1]);
    args = args.slice(2);
  } else {
    primary = JSON.parse(readFileSync(new URL('./node-soak.json', import.meta.url), 'utf8'));
    verifyReference(primary);
  }
  if (args[0] === '--replay' && args.length === 2) return replay(primary, args[1]);
  const smoke = paired && args[0] === '--check-smoke' && args.length === 2;
  if (!smoke && (args[0] !== '--save' || args.length !== (paired ? 3 : 4))) throw new Error('Invalid arguments');
  const folder = paired ? args[1] : dirname(args[1]);
  const revision = join(folder, 'app-revision.txt');
  const marker = lstatSync(revision, { throwIfNoEntry: false });
  if ((paired || marker) && (!marker?.isFile() || readFileSync(revision, 'utf8').trim() !== primary.revision)) {
    throw new Error('Wrong build');
  }
  if (paired) {
    const build = join(folder, 'build.sha256');
    if (!lstatSync(build).isFile() || readFileSync(build, 'utf8').trim() !== primary.buildSha256) {
      throw new Error('Different Next.js build');
    }
  }
  const name = smoke ? 'observe-smoke' : 'observe';
  const log = paired ? join(folder, name + '.log') : args[1];
  const trace = paired ? join(folder, name, 'system.jsonl') : args[2];
  if (!lstatSync(log).isFile() || !lstatSync(trace).isFile()) throw new Error('Expected regular files');
  const events = readTrace(log);
  const rows = readTrace(trace);
  if (smoke) {
    const counts = verifyObservationSmoke(events, rows);
    runInterval(join(folder, name), events);
    return counts;
  }
  const result = record(primary, events, rows, true);
  if (!result.summary.review) return result.summary;
  if (paired) runInterval(join(folder, 'observe'), result.events);
  const output = args.at(-1);
  writeFileSync(output, encode(result), { flag: 'wx', mode: 0o600 });
  return replay(primary, output);
}

try {
  const report = run(process.argv.slice(2));
  if (report.mode === '--observe-smoke') {
    console.log(JSON.stringify(report));
  } else if (report.review) {
    console.log(JSON.stringify(report, null, 2));
    if (report.review.length || report.previous?.review.length) process.exitCode = 3;
  } else {
    console.error('Incomplete observation: ' + report.queries + '/121 queries, ' + report.pairs + '/120 pairs');
    process.exitCode = 2;
  }
} catch {
  console.error('Invalid observation or file error. Check the archive, revision and observation inputs.');
  process.exitCode = 1;
}
