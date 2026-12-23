// Preloaded only for --plans. Observe the messages already sent to pgSyncWorker
// without modifying its query dispatcher or delaying its synchronous replies.
import { BroadcastChannel, isMainThread, parentPort, workerData } from 'node:worker_threads';
import pg from 'pg';
import { checkFixture } from './fixture.mjs';
import { explainReads, transactionRead } from './plans.mjs';

checkFixture(process.env);
const bus = new BroadcastChannel('assetpilot-benchmark-plans');
bus.unref();
if (isMainThread) {
  process.on('message', (command) => {
    if (command === 'begin-plans' || command === 'end-plans') bus.postMessage(command);
  });
  bus.onmessage = ({ data }) => process.send(data);
} else if (workerData?.pgPoolConfig) {
  let captured;
  parentPort.on('message', (message) => {
    if (!captured) return;
    try {
      const query = transactionRead(message);
      if (query) captured.push(query);
    } catch {
      captured = undefined;
    }
  });
  bus.onmessage = async ({ data }) => {
    if (data === 'begin-plans') {
      captured = [];
      bus.postMessage({ type: 'plans-ready' });
    } else if (data === 'end-plans') {
      const reads = captured;
      captured = undefined;
      try {
        const client = new pg.Client({ connectionString: process.env.DATABASE_URL, connectionTimeoutMillis: 5000 });
        await client.connect();
        let plans;
        try {
          plans = await explainReads(client, reads);
        } finally {
          await client.end();
        }
        bus.postMessage({ type: 'plans', plans });
      } catch {
        // Never send a pg error, raw query plan or query values to the parent.
        bus.postMessage({ type: 'plans-failed' });
      }
    }
  };
}
