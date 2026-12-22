// The benchmark never loads live exchange rates or contacts external providers.
import { checkFixture } from './fixture.mjs';
checkFixture(process.env);
const local = globalThis.fetch;
globalThis.fetch = (input, options) => {
  const target = new URL(input instanceof Request ? input.url : input);
  if (target.hostname !== '127.0.0.1') throw new Error('Non-local request in benchmark');
  return local(input, options);
};
