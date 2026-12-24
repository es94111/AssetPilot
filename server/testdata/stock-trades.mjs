// 由 internal/stocks 的測試呼叫，在拋棄式測試庫用現行 Node 程式執行同一批函式與請求。
// 標準輸入是 { user, now, calls: [[函式名稱, ...參數]], requests: [{ method, path, body }] }。
import { readFileSync } from 'node:fs';
import { NextRequest } from 'next/server';
import { getDB, initDB } from '../../lib/db.ts';
import { createLoginSession } from '../../lib/sessionHelpers.ts';
import * as helpers from '../../lib/stockHelpers.ts';
import * as holdings from '../../lib/stockHoldings.ts';
import * as realized from '../../app/api/stock-realized/route.ts';
import * as realizedPL from '../../app/api/stock-realized-pl/route.ts';
import * as trades from '../../app/api/stock-transactions/route.ts';
import * as trade from '../../app/api/stock-transactions/[id]/route.ts';
import * as batch from '../../app/api/stock-transactions/batch-delete/route.ts';

if (!/_(test|e2e)$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只能連到測試資料庫');
const { user, now, calls, requests } = JSON.parse(readFileSync(0, 'utf8'));
await initDB();
getDB().run('UPDATE system_settings SET stock_auto_update_enabled = 0 WHERE id = 1');
// 時鐘從 now 開始，每次讀取都往後一毫秒。清單的先後與「今年」才不受執行當下影響。
const RealDate = Date;
let clock = now;
globalThis.Date = class extends RealDate {
  constructor(...args) { super(...(args.length ? args : [++clock])); }
  static now() { return ++clock; }
};
const stocks = { ...helpers, ...holdings };
const attempt = (fn) => { try { return fn(); } catch (e) { return { thrown: e.message }; } };
const answers = calls.map(([name, ...args]) => attempt(() => stocks[name](user, ...args)));

const routes = { '/api/stock-realized': realized, '/api/stock-realized-pl': realizedPL, '/api/stock-transactions': trades, '/api/stock-transactions/batch-delete': batch };
const { token } = createLoginSession(user, 0, {});
const responses = [];
console.error = () => {};
for (const { method, path, body } of requests) {
  // {{3}} 換成第 3 個請求新增的識別碼，兩邊各用自己的。
  const fill = (text) => text.replace(/\{\{(\d+)\}\}/g, (_, n) => responses[n]?.body?.id ?? 'missing');
  const url = new URL(fill(path), 'http://localhost');
  const route = routes[url.pathname] ?? trade;
  const headers = { Cookie: 'authToken=' + token, Origin: url.origin, 'Content-Type': 'application/json' };
  try {
    const request = new NextRequest(url, { method, headers, body: method === 'GET' ? undefined : fill(body) });
    const response = await route[method](request, { params: Promise.resolve({ id: url.pathname.split('/').pop() }) });
    responses.push({ status: response.status, body: await response.json() });
  } catch {
    responses.push({ status: 500, body: null });
  }
}
process.stdout.write('\n' + JSON.stringify({ answers, responses }) + '\n', () => process.exit(0));
