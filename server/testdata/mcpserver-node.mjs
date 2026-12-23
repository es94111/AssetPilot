// 用現行 Node 程式依序回應同一批 MCP 請求，再列出資料表的內容，讓 internal/mcpserver 的測試比對。
// 從標準輸入讀取工作清單，結果寫到第一個參數指定的檔案。只能連到測試建立的拋棄式資料庫。
import { readFileSync, writeFileSync } from 'node:fs';

const { steps, tables } = JSON.parse(readFileSync(0, 'utf8'));
if (!/^\/ap_[0-9a-f]+_test$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只接受測試專用的資料庫');

const { initDB, getDB, queryAll } = await import('../../lib/db.ts');
await initDB();
const { NextRequest } = await import('next/server');
const route = await import('../../app/api/mcp/route.ts');

// 每一步的時間由測試指定，兩邊寫進資料庫的時間才會相同。
const RealDate = Date;
let now = 0;
globalThis.Date = class extends RealDate {
  constructor(...args) { super(...(args.length ? args : [now])); }
  static now() { return now; }
};

const out = [];
for (const { at, sql, method, headers, body } of steps) {
  now = at;
  if (sql) {
    getDB().run(sql);
    out.push(null);
    continue;
  }
  const response = await route[method](new NextRequest('http://localhost:3000/api/mcp', { method, headers, body }));
  out.push({ status: response.status, headers: Object.fromEntries(response.headers), body: await response.text() });
}
const rows = tables.map((name) => queryAll(`SELECT to_jsonb(t)::text AS row FROM ${name} t ORDER BY ctid`).map(({ row }) => row));
writeFileSync(process.argv[2], JSON.stringify({ responses: out, rows }));
process.exit(0);
