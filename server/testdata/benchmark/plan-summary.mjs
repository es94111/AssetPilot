import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { isDeepStrictEqual } from 'node:util';
import { median } from './metrics.mjs';
import { validatePlans } from './plans.mjs';
import { checkStart, readEvents } from './summary.mjs';

const names = ['dashboard', 'transactions', 'reports'];

function routeTotals(batches) {
  const totals = (key) => batches.map((plans) => plans.reduce((sum, p) => sum + p[key], 0));
  // PostgreSQL reports milliseconds to three decimal places. Add whole microseconds.
  const executionMs = batches.map((plans) =>
    plans.reduce((sum, p) => sum + Math.round(p.executionMs * 1000), 0) / 1000);
  return {
    statements: batches.map((plans) => plans.length),
    executionMs, medianMs: median(executionMs),
    sharedHits: totals('sharedHits'), sharedReads: totals('sharedReads'),
    tempReads: totals('tempReads'), tempWrites: totals('tempWrites'),
  };
}

export function comparePlans(previous, current, fixture) {
  if (previous.length !== 3 || current.length !== 3) throw new Error('Expected three runs of each build');
  const seen = new Set();
  const batches = [...previous, ...current].map((run) => {
    const first = checkStart(run, { ...fixture, mode: '--plans' });
    if (run.length !== first + names.length + 1 ||
        !isDeepStrictEqual(run.at(-1), { event: 'complete', mode: '--plans' })) throw new Error('Incomplete plans');
    const readings = names.map((name, i) => {
      const row = run[first + i];
      if (row.event !== 'plans' || row.name !== name || Object.keys(row).length !== 3) {
        throw new Error('Unexpected route');
      }
      return validatePlans(row.plans);
    });
    // Startup, warmup and file names do not identify independent measurements.
    const times = JSON.stringify(readings.map((rows) => rows.map((p) => [p.planningMs, p.executionMs])));
    if (seen.has(times)) throw new Error('Repeated plan observations');
    seen.add(times);
    return readings;
  });

  const routes = {};
  for (const [i, name] of names.entries()) {
    const rows = batches.map((run) => run[i]);
    const same = (select) => rows.slice(1).every((r) => isDeepStrictEqual(r.map(select), rows[0].map(select)));
    routes[name] = {
      previous: routeTotals(rows.slice(0, 3)), current: routeTotals(rows.slice(3)),
      sameReads: same((p) => p.id),
      sameScans: same((p) => p.scans),
    };
  }
  const sha256 = createHash('sha256').update(JSON.stringify({ previous, current })).digest('hex');
  return { routes, sha256 };
}

export function replayPlans(record) {
  const read = (name) => JSON.parse(readFileSync(new URL('../' + name, import.meta.url), 'utf8'));
  const original = read('node-baseline.json');
  const updated = read('node-latency-fa7d3099.json');
  const revisions = [original.revision, updated.revision];
  if (!isDeepStrictEqual(original.summary.fixture, updated.summary.fixture) || updated.database !== original.database) {
    throw new Error('Different plan references');
  }
  const { previous, current } = record;
  const summary = comparePlans(previous, current, updated.summary.fixture);
  if (!isDeepStrictEqual(record, { revisions, database: updated.database, previous, current, summary })) {
    throw new Error('Recorded plans differ from observations');
  }
  return summary;
}

if (import.meta.main) {
  try {
    const paths = process.argv.slice(2);
    if (paths.length === 0) {
      const saved = JSON.parse(readFileSync(new URL('../node-plans.json', import.meta.url), 'utf8'));
      console.log(JSON.stringify(replayPlans(saved), null, 2));
    } else if (paths.length === 6) {
      const runs = paths.map(readEvents);
      const baseline = JSON.parse(readFileSync(new URL('../node-baseline.json', import.meta.url), 'utf8'));
      console.log(JSON.stringify(comparePlans(runs.slice(0, 3), runs.slice(3), baseline.summary.fixture), null, 2));
    } else {
      throw new Error('Expected six logs');
    }
  } catch {
    console.error('Invalid plan observations. Supply three logs from each build, or no arguments for replay.');
    process.exitCode = 1;
  }
}
