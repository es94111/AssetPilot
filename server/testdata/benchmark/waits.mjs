// Test launcher only. runPg posts one statement and waits on the same
// SharedArrayBuffer before posting the next. Do not retain the SQL or values.
import { once } from 'node:events';
import { transactionRead } from './plans.mjs';

// One fresh Next.js process per run. Keep identity across requests without
// retaining a worker or shared buffer after the application releases it.
const workers = new WeakSet();
const buffers = new WeakSet();

export function trackWaits(worker, atomics, micros = () => performance.now() * 1000) {
  const post = worker.postMessage;
  const wait = atomics.wait;
  const totals = { reads: 0, readUs: 0, other: 0, otherUs: 0, firstWorkers: 0, firstBuffers: 0, maxReplyBytes: 0 };
  let pending;
  let invalid = false;
  worker.postMessage = function (message, ...rest) {
    if (message?.shared instanceof SharedArrayBuffer && typeof message.sql === 'string') {
      if (pending) invalid = true;
      try {
        pending = { sender: this, shared: message.shared, read: !!transactionRead(message), start: micros() };
      } catch {
        // Do not change the application's behavior if the diagnostic fails.
        invalid = true;
      }
    }
    return post.call(this, message, ...rest);
  };
  atomics.wait = function (state, index, value, ...rest) {
    const result = wait.call(this, state, index, value, ...rest);
    if (pending && state.buffer === pending.shared && state.byteOffset === 0 && index === 0 && value === 0) {
      const elapsed = micros() - pending.start;
      if ((result !== 'ok' && result !== 'not-equal') || Atomics.load(state, 0) !== 1) invalid = true;
      // pgSyncWorker stores the encoded length in the second header word
      // before signalling. Never inspect the response bytes themselves.
      const length = state.length >= 2 ? Atomics.load(state, 1) : 0;
      if (length < 1 || length > pending.shared.byteLength - 8) invalid = true;
      totals.maxReplyBytes = Math.max(totals.maxReplyBytes, length);
      if (!workers.has(pending.sender)) {
        workers.add(pending.sender);
        totals.firstWorkers++;
      }
      if (!buffers.has(pending.shared)) {
        buffers.add(pending.shared);
        totals.firstBuffers++;
      }
      totals[pending.read ? 'reads' : 'other']++;
      totals[pending.read ? 'readUs' : 'otherUs'] += elapsed;
      pending = undefined;
    }
    return result;
  };
  return () => {
    worker.postMessage = post;
    atomics.wait = wait;
    if (pending || invalid) throw new Error('Incomplete worker measurement');
    return { ...totals, readUs: Math.round(totals.readUs), otherUs: Math.round(totals.otherUs) };
  };
}

export function requestTimes(httpUs, counters) {
  const { reads, readUs, other, otherUs, firstWorkers, firstBuffers, maxReplyBytes } = counters ?? {};
  const values = [httpUs, reads, readUs, other, otherUs, firstWorkers, firstBuffers, maxReplyBytes];
  if (!values.every((n) => Number.isSafeInteger(n) && n >= 0) ||
      firstWorkers > reads + other || firstBuffers > reads + other ||
      // local.mjs does not inherit a result buffer override.
      !maxReplyBytes || maxReplyBytes > 64 * 1024 * 1024 ||
      !reads || !readUs || ((other === 0) !== (otherUs === 0)) || readUs + otherUs > httpUs ||
      Object.keys(counters).length !== 7) throw new Error('Invalid worker counters');
  return { reads, readUs, other, otherUs, httpUs, firstWorkers, firstBuffers, maxReplyBytes };
}

export async function measureWaits({ child, measure }) {
  async function exchange(command) {
    const reply = once(child, 'message', { signal: AbortSignal.timeout(10000) });
    child.send(command);
    return (await reply)[0];
  }
  if (await exchange('begin-waits') !== 'waits-ready') throw new Error('Worker timer not ready');
  let ms;
  try {
    ms = await measure();
  } catch (error) {
    // Restore the hooks if the child is still alive. Keep the HTTP failure.
    if (child.connected !== false) await exchange('end-waits').catch(() => {});
    throw error;
  }
  return requestTimes(Math.round(ms * 1000), await exchange('end-waits'));
}
