// Test launcher only. runPg posts one statement and waits on the same
// SharedArrayBuffer before posting the next. Do not retain the SQL or values.
import { once } from 'node:events';
import { transactionRead } from './plans.mjs';

export function trackWaits(worker, atomics, micros = () => performance.now() * 1000) {
  const post = worker.postMessage;
  const wait = atomics.wait;
  const totals = { reads: 0, readUs: 0, other: 0, otherUs: 0 };
  let pending;
  let invalid = false;
  worker.postMessage = function (message, ...rest) {
    if (message?.shared instanceof SharedArrayBuffer && typeof message.sql === 'string') {
      if (pending) invalid = true;
      try {
        pending = { shared: message.shared, read: !!transactionRead(message), start: micros() };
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
  const { reads, readUs, other, otherUs } = counters ?? {};
  if (![httpUs, reads, readUs, other, otherUs].every((n) => Number.isSafeInteger(n) && n >= 0) ||
      !reads || !readUs || ((other === 0) !== (otherUs === 0)) || readUs + otherUs > httpUs ||
      Object.keys(counters).length !== 4) throw new Error('Invalid worker counters');
  return { reads, readUs, other, otherUs, httpUs };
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
