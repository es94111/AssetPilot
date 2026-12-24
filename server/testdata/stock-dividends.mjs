// 由 internal/dividends 的測試呼叫，在拋棄式測試庫用現行 Node 程式執行同一批請求。
// 標準輸入是 { user, now, requests: [{ method, path, body }], replies: { 網址片段: 內容或狀態碼 } }。
import { readFileSync } from 'node:fs';
import { NextRequest } from 'next/server';
import { getDB, initDB } from '../../lib/db.ts';
import { createLoginSession } from '../../lib/sessionHelpers.ts';
import * as dividends from '../../app/api/stock-dividends/route.ts';
import * as dividend from '../../app/api/stock-dividends/[id]/route.ts';
import * as batch from '../../app/api/stock-dividends/batch-delete/route.ts';
import * as sync from '../../app/api/stock-dividends/sync/route.ts';

if (!/_(test|e2e)$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只能連到測試資料庫');
const { user, now, requests, replies } = JSON.parse(readFileSync(0, 'utf8'));
await initDB();
getDB().run('UPDATE system_settings SET stock_auto_update_enabled = 0 WHERE id = 1');
const { token } = createLoginSession(user, 0, {});

// 時鐘從 now 開始，每次讀取都往後一毫秒。
const RealDate = Date;
let clock = now;
globalThis.Date = class extends RealDate {
  constructor(...args) { super(...(args.length ? args : [++clock])); }
  static now() { return ++clock; }
};
// 不連外網，也不真的等待每次查詢的間隔，只記下等了多久。
const calls = [];
const waits = [];
globalThis.fetch = async (url) => {
  calls.push(String(url));
  const reply = Object.entries(replies).find(([key]) => String(url).includes(key))?.[1] ?? 404;
  return typeof reply === 'number' ? new Response('', { status: reply }) : Response.json(reply);
};
const realTimeout = globalThis.setTimeout;
globalThis.setTimeout = (fn, ms, ...args) => {
  if (ms !== 500 && ms !== 2000) return realTimeout(fn, ms, ...args);
  waits.push(ms);
  return realTimeout(fn, 0, ...args);
};

const routes = { '/api/stock-dividends': dividends, '/api/stock-dividends/batch-delete': batch, '/api/stock-dividends/sync': sync };
const responses = [];
console.error = () => {};
for (const { method, path, body } of requests) {
  // {{3}} 換成第 3 個請求新增的識別碼，兩邊各用自己的。
  const fill = (text) => text.replace(/\{\{(\d+)\}\}/g, (_, n) => responses[n]?.body?.id ?? 'missing');
  const url = new URL(fill(path), 'http://localhost');
  const route = routes[url.pathname] ?? dividend;
  const headers = { Cookie: 'authToken=' + token, Origin: url.origin, 'Content-Type': 'application/json' };
  try {
    const request = new NextRequest(url, { method, headers, body: method === 'GET' ? undefined : fill(body) });
    const response = await route[method](request, { params: Promise.resolve({ id: url.pathname.split('/').pop() }) });
    responses.push({ status: response.status, body: await response.json(), calls: calls.splice(0), waits: waits.splice(0) });
  } catch {
    responses.push({ status: 500, body: null, calls: calls.splice(0), waits: waits.splice(0) });
  }
}
process.stdout.write('\n' + JSON.stringify(responses) + '\n', () => process.exit(0));
