// 由 internal/stockfiles 與 internal/stockperf 的測試呼叫，在拋棄式測試庫用現行 Node 路由執行同一批請求。
// 標準輸入是 { now, market, requests: [{ user, method, path, body }] }，輸出每個回應的狀態、標頭與 base64 內容。
// 對外連線一律轉給 market，由 Go 測試提供和自己相同的股價。沒有給 market 時一律失敗。
import { readFileSync } from 'node:fs';
import { NextRequest } from 'next/server';
import { getDB, initDB } from '../../lib/db.ts';
import { createLoginSession } from '../../lib/sessionHelpers.ts';
import * as tradeImport from '../../app/api/stock-transactions/import/route.ts';
import * as tradeExport from '../../app/api/stock-transactions/export/route.ts';
import * as dividendImport from '../../app/api/stock-dividends/import/route.ts';
import * as dividendExport from '../../app/api/stock-dividends/export/route.ts';
import * as performance from '../../app/api/stock-performance/route.ts';

if (!/_(test|e2e)$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只能連到測試資料庫');
const { now, market, requests } = JSON.parse(readFileSync(0, 'utf8'));
const network = globalThis.fetch;
globalThis.fetch = (url, init) => {
  if (!market) throw new Error('測試不連外網');
  return network(market + '?url=' + encodeURIComponent(url), init);
};
await initDB();
getDB().run('UPDATE system_settings SET stock_auto_update_enabled = 0 WHERE id = 1');
// 時鐘從 now 開始，每次讀取都往後一毫秒。
const RealDate = Date;
let clock = now;
globalThis.Date = class extends RealDate {
  constructor(...args) { super(...(args.length ? args : [++clock])); }
  static now() { return ++clock; }
};
// 歷史股價失敗時的重試間隔，不真的等待。
const realTimeout = globalThis.setTimeout;
globalThis.setTimeout = (fn, ms, ...args) => realTimeout(fn, ms === 250 || ms === 500 ? 0 : ms, ...args);

const routes = {
  '/api/stock-transactions/import': tradeImport, '/api/stock-transactions/export': tradeExport,
  '/api/stock-dividends/import': dividendImport, '/api/stock-dividends/export': dividendExport, '/api/stock-performance': performance,
};
const tokens = new Map();
const responses = [];
console.error = console.warn = () => {};
for (const { user, method, path, body } of requests) {
  if (!tokens.has(user)) tokens.set(user, createLoginSession(user, 0, {}).token);
  const url = new URL(path, 'http://localhost');
  const headers = { Cookie: 'authToken=' + tokens.get(user), Origin: url.origin, 'Content-Type': 'application/json' };
  const response = await routes[url.pathname][method](new NextRequest(url, { method, headers, body: method === 'GET' ? undefined : body }));
  responses.push({
    status: response.status, type: response.headers.get('content-type'), name: response.headers.get('content-disposition') ?? '',
    body: Buffer.from(await response.arrayBuffer()).toString('base64'),
  });
}
process.stdout.write('\n' + JSON.stringify(responses) + '\n', () => process.exit(0));
