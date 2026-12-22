// Loaded only by --waits in a disposable Next.js process. Never call into
// the database or send query text, result data or exceptions over IPC.
import { isMainThread, Worker } from 'node:worker_threads';
import { checkFixture } from './fixture.mjs';
import { trackWaits } from './waits.mjs';

checkFixture(process.env);
if (isMainThread) {
  let finish;
  process.on('message', (command) => {
    if (command === 'begin-waits' && !finish) {
      finish = trackWaits(Worker.prototype, Atomics);
      process.send('waits-ready');
    } else if (command === 'end-waits' && finish) {
      const end = finish;
      finish = undefined;
      try {
        process.send(end());
      } catch {
        process.send('waits-failed');
      }
    } else if (command === 'begin-waits' || command === 'end-waits') {
      process.send('waits-failed');
    }
  });
}
