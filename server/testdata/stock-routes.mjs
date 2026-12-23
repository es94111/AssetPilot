// 在拋棄式測試庫依序執行任何一支 Node 路由，讓 Go 測試和 Node 比對。
// 標準輸入是 { now, market, requests: [{ user, method, path, body, now? }], mail: [使用者] }，輸出每個回應的狀態與文字。
// 對外連線一律轉給 market，由 Go 測試回答。路由依網址到 app/api 尋找，[id] 這類資料夾會對應到網址的那一段。
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { NextRequest } from 'next/server';
import { getDB, initDB } from '../../lib/db.ts';
import { initializeKeyring } from '../../lib/keyring.ts';
import { createLoginSession } from '../../lib/sessionHelpers.ts';
import { __setNowMs } from '../../lib/userTime.ts';

if (!/_(test|e2e)$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只能連到測試資料庫');
const { now, market, requests, mail = [] } = JSON.parse(readFileSync(0, 'utf8'));
const network = globalThis.fetch;
globalThis.fetch = (url, init) => network(market + '?url=' + encodeURIComponent(url), init);
await initDB();
initializeKeyring();
getDB().run('UPDATE system_settings SET stock_auto_update_enabled = 0 WHERE id = 1');
const RealDate = Date;
let clock = now;
globalThis.Date = class extends RealDate {
  constructor(...args) { super(...(args.length ? args : [++clock])); }
  static now() { return ++clock; }
};
__setNowMs(now);
const realTimeout = globalThis.setTimeout;
globalThis.setTimeout = (fn, ms, ...args) => realTimeout(fn, [250, 500, 2000].includes(ms) ? 0 : ms, ...args);

const loaded = new Map();
async function find(pathname) {
  let dir = 'app/api';
  const params = {};
  for (const part of pathname.replace(/^\/api\//, '').split('/')) {
    if (existsSync(`${dir}/${part}`)) { dir += '/' + part; continue; }
    const slot = readdirSync(dir).find((name) => /^\[\w+\]$/.test(name));
    if (!slot) throw new Error('找不到路由 ' + pathname);
    params[slot.slice(1, -1)] = decodeURIComponent(part);
    dir += '/' + slot;
  }
  if (!loaded.has(dir)) loaded.set(dir, await import(pathToFileURL(`${process.cwd()}/${dir}/route.ts`).href));
  return { route: loaded.get(dir), params };
}

const tokens = new Map();
const responses = [];
console.error = console.warn = () => {};
for (const { user, method, path, body, now: at } of requests) {
  if (at && at !== clock) { clock = at; __setNowMs(at); tokens.clear(); } // 時間可能跳很遠，重新登入
  if (!tokens.has(user)) tokens.set(user, createLoginSession(user, 0, {}).token);
  const url = new URL(path, 'http://localhost');
  const headers = { Cookie: 'authToken=' + tokens.get(user), Origin: url.origin, 'Content-Type': 'application/json' };
  try {
    const { route, params } = await find(url.pathname);
    const response = await route[method](new NextRequest(url, { method, headers, body: method === 'GET' ? undefined : body || '{}' }), { params: Promise.resolve(params) });
    responses.push({ status: response.status, text: await response.text() });
  } catch (e) {
    responses.push({ status: 500, text: String(e?.stack ?? e) });
  }
}
if (mail.length) {
  const { buildUserStatsReport } = await import('../../lib/statsEmailReport.ts');
  for (const user of mail) responses.push({ status: 200, text: JSON.stringify(buildUserStatsReport(user, 'daily', 'Asia/Taipei')) });
}
process.stdout.write('\n' + JSON.stringify(responses) + '\n', () => process.exit(0));
