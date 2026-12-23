// Standalone diagnostic preload. It is never used by --latency or --soak.
import { BroadcastChannel, isMainThread, workerData } from 'node:worker_threads';
import { getHeapCodeStatistics, getHeapSpaceStatistics, getHeapStatistics } from 'node:v8';
import { checkFixture } from './fixture.mjs';

checkFixture(process.env);
// The long observation must never force collection, including on the DB worker.
const variant = new URL(import.meta.url).search;
const live = variant === '?live';
if (variant === '?no-opt' && !['--no-maglev', '--no-turbofan'].every((flag) => process.execArgv.includes(flag))) {
  throw new Error('Optimizer control flags missing');
}
if (live === (typeof globalThis.gc === 'function')) throw new Error('Unexpected GC configuration');

function usage() {
  const { heapUsed, external, arrayBuffers } = process.memoryUsage();
  return { heapUsed, external, arrayBuffers };
}

function externalUsage() {
  const { external, arrayBuffers } = process.memoryUsage();
  return { external, arrayBuffers };
}

function collect() {
  const before = usage();
  globalThis.gc();
  return { before, after: usage() };
}

// Read byte counters only. Heap-space counters and code metadata overlap,
// so keep them separate and never estimate object sizes by subtraction.
function heapBreakdown(kind) {
  if (!live) globalThis.gc();
  const heap = getHeapStatistics();
  const code = kind === 'heap' ? getHeapCodeStatistics() : null;
  const spaces = getHeapSpaceStatistics();
  const used = (name) => spaces.find((s) => s.space_name === name)?.space_used_size;
  if (kind === 'spaces' || live) {
    const physical = (name) => spaces.find((s) => s.space_name === name)?.physical_space_size;
    return {
      heapUsed: heap.used_heap_size, heapPhysical: heap.total_physical_size,
      ...(live ? externalUsage() : {}),
      newUsed: used('new_space'), newPhysical: physical('new_space'),
      oldUsed: used('old_space'), oldPhysical: physical('old_space'),
      largeUsed: used('large_object_space'), largePhysical: physical('large_object_space'),
      codePhysical: physical('code_space') + physical('code_large_object_space'),
    };
  }
  return {
    heapUsed: heap.used_heap_size, heapPhysical: heap.total_physical_size,
    oldSpace: used('old_space'), largeObjectSpace: used('large_object_space'),
    codeSpace: used('code_space') + used('code_large_object_space'),
    codeAndMetadata: code.code_and_metadata_size, bytecodeAndMetadata: code.bytecode_and_metadata_size,
  };
}

// A worker has its own V8 heap. Report each separately; RSS covers both.
// No request bodies or database parameters cross the diagnostic channel.
const bus = new BroadcastChannel('assetpilot-benchmark-memory');
bus.unref();
if (isMainThread) {
  process.on('message', (message) => {
    if (live ? message !== 'sample-live' : !['sample-heap', 'sample-spaces', 'sample-memory'].includes(message)) return;
    const kind = message.slice('sample-'.length);
    const rssBefore = process.memoryUsage.rss();
    bus.onmessage = ({ data }) => {
      bus.onmessage = null;
      if (kind !== 'memory') {
        process.send({ type: kind + '-sample', main: heapBreakdown(kind), worker: data, rssAfter: process.memoryUsage.rss() });
        return;
      }
      const main = collect();
      process.send({ type: 'memory-sample', main, worker: data, rssBefore, rssAfter: process.memoryUsage.rss() });
    };
    bus.postMessage(kind === 'memory' ? 'collect' : kind);
  });
} else if (workerData?.pgPoolConfig) {
  bus.onmessage = ({ data }) => {
    if (live) {
      if (data === 'live') bus.postMessage(heapBreakdown('live'));
      return;
    }
    if (data === 'collect') bus.postMessage(collect());
    if (data === 'heap' || data === 'spaces') bus.postMessage(heapBreakdown(data));
  };
}
