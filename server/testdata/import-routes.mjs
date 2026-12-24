// 由 internal/imports 的測試呼叫，在拋棄式測試庫用現行 Node 路由處理同一批匯入請求。
// 標準輸入是 [{ user, kind, body }]，body 是原始文字。最後一行輸出 [{ status, body }]。
// kind 是 transactions/export?format=csv 這類內容時改為匯出，body 是檔案的 base64。
import { createRequire } from 'node:module';
import { text } from 'node:stream/consumers';

if (!/_(test|e2e)$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只能連到測試資料庫');
globalThis.require = createRequire(import.meta.url);
const { initDB } = await import('../../lib/db.ts');
const { createLoginSession } = await import('../../lib/sessionHelpers.ts');
const { NextRequest } = await import('next/server');
await initDB();

const tokens = new Map();
const out = [];
for (const { user, kind, body } of JSON.parse(await text(process.stdin))) {
  if (!tokens.has(user)) tokens.set(user, createLoginSession(user, 0, {}).token);
  if (kind.includes('/export?')) {
    const { GET } = await import(`../../app/api/${kind.split('?')[0]}/route.ts`);
    const file = await GET(new NextRequest(`http://localhost/api/${kind}`, { headers: { Cookie: 'authToken=' + tokens.get(user) } }));
    out.push({ status: file.status, body: { file: Buffer.from(await file.arrayBuffer()).toString('base64') } });
    continue;
  }
  const { POST } = await import(`../../app/api/${kind}/import/route.ts`);
  const response = await POST(new NextRequest(`http://localhost/api/${kind}/import`, {
    method: 'POST', body,
    headers: { Cookie: 'authToken=' + tokens.get(user), Origin: 'http://localhost', 'Content-Type': 'application/json', 'User-Agent': 'import-test' },
  }));
  out.push({ status: response.status, body: await response.json() });
}
process.stdout.write('\n' + JSON.stringify(out) + '\n', () => process.exit(0));
