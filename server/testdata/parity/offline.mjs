// Loaded only into each temporary Next.js process with --import.
// A fetch to any other external URL must fail, even if a route catches the exception.
import { marketResponse } from './market.mjs';
import { appendFileSync, writeSync } from 'node:fs';
import crypto from 'node:crypto';
import { syncBuiltinESMExports } from 'node:module';
import { join } from 'node:path';
import { isMainThread } from 'node:worker_threads';

const { HOME, ENV_PATH, PARITY_LOG } = process.env;
if (!HOME || ENV_PATH !== join(HOME, '.env') || !['parity_a_test', 'parity_b_test'].includes(PARITY_LOG)) {
  throw new Error('Run with the parity test launcher');
}
// Observe the real issuer, including IDs never returned over HTTP (e.g.
// audit records). Only the test parent sees this pipe. Do not replace RNG.
if (isMainThread) {
  const issue = crypto.randomUUID;
  crypto.randomUUID = (...args) => {
    const id = issue(...args);
    writeSync(3, id + '\n');
    return id;
  };
  syncBuiltinESMExports();
}
function record(event) {
  appendFileSync(join(HOME, PARITY_LOG + '.calls'), event + '\n');
}
function reject() {
  record('unexpected');
  throw new Error('Unexpected external request in parity test');
}

if (process.env.PARITY_PUSH === '1') {
  const { installPushSink } = await import('./push.mjs');
  installPushSink(record, reject);
}
if (isMainThread && process.env.PARITY_ISSUANCE_NOW) {
  // Compare exact issuance times in local registration and login receipts.
  const { mock } = await import('node:test');
  mock.timers.enable({ apis: ['Date'], now: Number(process.env.PARITY_ISSUANCE_NOW) });
}
if (isMainThread && process.env.PARITY_NOW) {
  const { installTestClock } = await import('./clock.mjs');
  installTestClock(Number(process.env.PARITY_NOW), record, reject);
}
const provider = process.env.PARITY_PROVIDERS === '1' ? (await import('./providers.mjs')).providerResponse : null;
const recognize = process.env.PARITY_RECOGNITION === '1'
  ? (await import('./recognition.mjs')).installRecognition(record, reject) : null;
const objectRequest = process.env.PARITY_STORAGE === '1'
  ? (await import('./storage.mjs')).installStorage(record, reject) : null;
const local = globalThis.fetch;
globalThis.fetch = async (input, init) => {
  const url = new URL(input instanceof Request ? input.url : input);
  if (url.hostname === '127.0.0.1' || url.hostname === '[::1]') return local(input, init);
  if (provider) return provider(new Request(input, init), record, reject);
  if (recognize) return recognize(url, init);
  if (objectRequest) return objectRequest(url, init);
  if (process.env.PARITY_MARKET === '1') {
    const response = marketResponse(url, record);
    if (response) return response;
  }
  if (url.href !== 'https://mdata-mcp.invos.com.tw/invoice/mcp') return reject();
  const request = new Request(input, init);
  if (request.headers.get('authorization') !== 'Bearer inv_fixture_token') return reject();
  if (request.method !== 'POST') return new Response(null, { status: 405 });
  const { id, method, params } = await request.json();
  if (method === 'notifications/initialized') return new Response(null, { status: 202 });
  let result;
  if (method === 'initialize') {
    result = { protocolVersion: params.protocolVersion, capabilities: { tools: {} }, serverInfo: { name: 'fixture', version: '1' } };
  } else if (method === 'tools/call' && params.name === 'get_current_invoice_period') {
    record('period');
    result = { content: [], structuredContent: { period: '11512' } };
  } else if (method === 'tools/call' && params.name === 'list_invoices' &&
             params.arguments.period === '11512' && params.arguments.page === 1) {
    record('invoices');
    result = { content: [], structuredContent: {
      invoices: [{
        invoice_number: 'AB00000042', invoice_datetime: '2026-11-05 14:00:00 +0800',
        price: '120.00', currency: 'TWD', seller: { name: '測試店家' },
        items: [{ name: '食材', total_price: '120.00' }],
      }],
      paging: { current_page: 1, total_pages: 1, total_count: 1 },
    } };
  } else return reject();
  return Response.json({ jsonrpc: '2.0', id, result });
};
// Go 站與這個 Next.js 共用同一套替身，見 bridge.mjs。
if (isMainThread && process.env.PARITY_BRIDGE) {
  await (await import('./bridge.mjs')).installBridge(process.env.PARITY_BRIDGE, globalThis.fetch, record);
}
// PostgreSQL workers inherit --import. Only the server should signal readiness.
if (isMainThread) record('ready');
