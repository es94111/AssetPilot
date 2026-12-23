// 由 internal/stocks/stockapi 的測試呼叫，在拋棄式測試庫用現行 Node 路由執行同一批請求。
// 標準輸入是 { user, now, market, requests: [{ method, path, body }] }。
// 對外連線一律轉給 market，由 Go 測試提供和自己相同的股價。
import { readFileSync } from 'node:fs';
import { NextRequest } from 'next/server';
import { getDB, initDB } from '../../lib/db.ts';
import { createLoginSession } from '../../lib/sessionHelpers.ts';
import * as stocks from '../../app/api/stocks/route.ts';
import * as stock from '../../app/api/stocks/[id]/route.ts';
import * as cleanup from '../../app/api/stocks/cleanup/route.ts';
import * as settings from '../../app/api/stock-settings/route.ts';
import * as plans from '../../app/api/stock-recurring/route.ts';
import * as plan from '../../app/api/stock-recurring/[id]/route.ts';
import * as toggle from '../../app/api/stock-recurring/[id]/toggle/route.ts';
import * as run from '../../app/api/stock-recurring/process/route.ts';

if (!/_(test|e2e)$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只能連到測試資料庫');
const { user, now, market, requests } = JSON.parse(readFileSync(0, 'utf8'));
const network = globalThis.fetch;
globalThis.fetch = (url, init) => network(market + '?url=' + encodeURIComponent(url), init);
await initDB();
getDB().run('UPDATE system_settings SET stock_auto_update_enabled = 0 WHERE id = 1');
// 時鐘從 now 開始，每次讀取都往後一毫秒。
const RealDate = Date;
let clock = now;
globalThis.Date = class extends RealDate {
  constructor(...args) { super(...(args.length ? args : [++clock])); }
  static now() { return ++clock; }
};
const routes = [
  [/^\/api\/stocks$/, stocks], [/^\/api\/stocks\/cleanup$/, cleanup], [/^\/api\/stocks\/([^/]+)$/, stock], [/^\/api\/stock-settings$/, settings],
  [/^\/api\/stock-recurring$/, plans], [/^\/api\/stock-recurring\/process$/, run], [/^\/api\/stock-recurring\/([^/]+)$/, plan],
  [/^\/api\/stock-recurring\/([^/]+)\/toggle$/, toggle],
];
const { token } = createLoginSession(user, 0, {});
const responses = [];
console.error = console.warn = () => {};
for (const { method, path, body } of requests) {
  // {{3}} 換成第 3 個請求新增的識別碼，兩邊各用自己的。
  const fill = (text) => text.replace(/\{\{(\d+)\}\}/g, (_, n) => responses[n]?.id ?? 'missing');
  const url = new URL(fill(path), 'http://localhost');
  const [pattern, route] = routes.find(([p]) => p.test(url.pathname));
  const headers = { Cookie: 'authToken=' + token, Origin: url.origin, 'Content-Type': 'application/json' };
  try {
    const request = new NextRequest(url, { method, headers, body: method === 'GET' ? undefined : fill(body) });
    const response = await route[method](request, { params: Promise.resolve({ id: url.pathname.match(pattern)[1] }) });
    const text = await response.text();
    responses.push({ status: response.status, text, id: JSON.parse(text).id });
  } catch (e) {
    responses.push({ status: 500, text: String(e?.message ?? e) }); // 只用來除錯，不比對
  }
}
process.stdout.write('\n' + JSON.stringify(responses) + '\n', () => process.exit(0));
