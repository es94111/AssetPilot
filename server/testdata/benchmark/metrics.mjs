import { once } from 'node:events';

// Never change the runtime flags of the primary measurements. The separate
// control uses the same heap counters with the two optimizing compilers off.
export function probeOptions(mode) {
  if (!['--heap', '--heap-no-opt', '--spaces', '--memory'].includes(mode)) return [];
  const control = mode === '--heap-no-opt';
  return [
    ...(control ? ['--no-maglev', '--no-turbofan'] : []),
    '--expose-gc', '--import', './server/testdata/benchmark/memory-probe.mjs' + (control ? '?no-opt' : ''),
  ];
}

// The diagnostic preload reports bytes for two separate V8 heaps.
// Never serialize arbitrary IPC payloads to the fixture log.
export function memorySample(reply) {
  const counter = (n) => Number.isSafeInteger(n) && n >= 0;
  const valid = (usage) => usage && Object.keys(usage).length === 3 &&
    counter(usage.heapUsed) && usage.heapUsed > 0 && counter(usage.external) && counter(usage.arrayBuffers);
  const pair = (heap) => heap && Object.keys(heap).length === 2 && valid(heap.before) && valid(heap.after);
  if (reply?.type !== 'memory-sample' || !pair(reply.main) || !pair(reply.worker) ||
      !counter(reply.rssBefore) || !counter(reply.rssAfter) || !reply.rssBefore || !reply.rssAfter) {
    throw new Error('Invalid memory counters');
  }
  const { main, worker, rssBefore, rssAfter } = reply;
  return { main, worker, rssBefore, rssAfter };
}

export const heapFields = ['heapUsed', 'heapPhysical', 'oldSpace', 'largeObjectSpace',
  'codeSpace', 'codeAndMetadata', 'bytecodeAndMetadata'];

export const spaceFields = ['heapUsed', 'heapPhysical', 'newUsed', 'newPhysical',
  'oldUsed', 'oldPhysical', 'largeUsed', 'largePhysical', 'codePhysical'];

// Never log an arbitrary IPC payload or mix different diagnostic modes.
function counters(reply, kind, fields) {
  const valid = (heap) => heap && Object.keys(heap).length === fields.length &&
    fields.every((key) => Number.isSafeInteger(heap[key]) && heap[key] >= 0) &&
    heap.heapUsed > 0 && heap.heapPhysical > 0;
  if (reply?.type !== kind + '-sample' || !valid(reply.main) || !valid(reply.worker) ||
      !Number.isSafeInteger(reply.rssAfter) || reply.rssAfter <= 0) {
    throw new Error('Invalid ' + kind + ' counters');
  }
  const { main, worker, rssAfter } = reply;
  return { main, worker, rssAfter };
}

export const heapSample = (reply) => counters(reply, 'heap', heapFields);
export const spaceSample = (reply) => counters(reply, 'spaces', spaceFields);

export const liveFields = [...spaceFields, 'external', 'arrayBuffers'];
export const liveSample = (reply) => counters(reply, 'live', liveFields);

export async function readLive(child) {
  const pending = once(child, 'message', { signal: AbortSignal.timeout(10000) });
  child.send('sample-live');
  const [reply] = await pending;
  return liveSample(reply);
}

// Space diagnostics extend the series beyond step 120 to check for a plateau.
// Collect only at the start and after each full rotation of twenty users.
export async function diagnoseMemory({ mode, users, measure, child, report }) {
  if (!['--memory', '--heap', '--spaces'].includes(mode)) throw new Error('Expected a diagnostic mode');
  if (users.length !== 20) throw new Error('Expected twenty users');
  const event = mode.slice(2);
  const validate = { heap: heapSample, memory: memorySample, spaces: spaceSample }[event];
  // Keep the burst below proxy.ts's 600 requests per 15 minutes.
  // 181 triples leave room for readiness checks and three warmups.
  const lastStep = mode === '--spaces' ? 180 : 120;
  for (let step = 0; step <= lastStep; step++) {
    for (const name of ['dashboard', 'transactions', 'reports']) {
      await measure(name, users[step % users.length]);
    }
    if (step % users.length !== 0) continue;
    const pending = once(child, 'message', { signal: AbortSignal.timeout(10000) });
    child.send('sample-' + event);
    const [result] = await pending;
    report(event, { step, ...validate(result) });
  }
}

// Metrics are in milliseconds. p95 uses the nearest-rank definition.
export function median(samples) {
  if (!samples.length || !samples.every((x) => Number.isFinite(x) && x >= 0)) throw new Error('Expected nonnegative measurements');
  const values = samples.toSorted((a, b) => a - b);
  const pivot = Math.floor(values.length / 2);
  return values.length % 2 ? values[pivot] : (values[pivot - 1] + values[pivot]) / 2;
}

export function distribution(samples) {
  if (samples.length < 20) throw new Error('Need at least 20 samples to report p95');
  return {
    count: samples.length, median: median(samples),
    p95: samples.toSorted((a, b) => a - b)[Math.ceil(samples.length * 0.95) - 1],
  };
}

export function acrossRuns(runs) {
  if (runs.length !== 3) throw new Error('Need exactly three complete runs');
  const summaries = runs.map(distribution);
  if (!summaries.every((s) => s.count === summaries[0].count)) throw new Error('Inconsistent sample counts');
  return {
    median: median(summaries.map((s) => s.median)),
    p95: median(summaries.map((s) => s.p95)),
  };
}

// All clients in a wave start together. Keep a client's own cookie across
// waves. Do not silently discard failed HTTP requests or retry a slow wave.
export async function sample(users, count, request) {
  if (![1, 20].includes(users.length) || count < 20 || !Number.isSafeInteger(count) || count % users.length !== 0) {
    throw new Error('Expected complete waves for one or twenty users');
  }
  const timings = [];
  for (let i = 0; i < count; i += users.length) {
    timings.push(...await Promise.all(users.map((user) => request(user))));
  }
  return timings;
}
