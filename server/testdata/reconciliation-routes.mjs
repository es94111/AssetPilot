// 由 internal/reconciliation 的測試呼叫，在拋棄式測試庫用現行 Node 路由依序處理請求。
// 標準輸入是 [{ user, method, path, body }]，body 是原始文字。最後一行輸出 [{ status, body }]。
// {{profile}} 與 {{session}} 會換成這個使用者最近一次建立的識別碼。
import { createRequire } from 'node:module';
import { text } from 'node:stream/consumers';

if (!/_(test|e2e)$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只能連到測試資料庫');
globalThis.require = createRequire(import.meta.url);
const { initDB } = await import('../../lib/db.ts');
const { createLoginSession } = await import('../../lib/sessionHelpers.ts');
const { NextRequest } = await import('next/server');
await initDB();

const base = '../../app/api/reconciliation/';
const routes = {
  import: await import(base + 'import/route.ts'), profiles: await import(base + 'profiles/route.ts'),
  sessions: await import(base + 'sessions/route.ts'), session: await import(base + 'sessions/[sessionId]/route.ts'),
};
const [tokens, saved, out] = [new Map(), new Map(), []];
for (const { user, method, path, body } of JSON.parse(await text(process.stdin))) {
  if (!tokens.has(user)) {
    tokens.set(user, createLoginSession(user, 0, {}).token);
    saved.set(user, { profile: 'none', session: 'none' });
  }
  const ids = saved.get(user);
  const fill = (s) => s.replace(/\{\{(\w+)\}\}/g, (_, name) => ids[name]);
  const url = 'http://localhost/api/reconciliation/' + fill(path);
  const [name, sessionId] = new URL(url).pathname.split('/').slice(3);
  const request = new NextRequest(url, {
    method, body: method === 'POST' ? fill(body) : undefined,
    headers: { Cookie: 'authToken=' + tokens.get(user), Origin: 'http://localhost', 'Content-Type': 'application/json', 'User-Agent': 'recon-test' },
  });
  try {
    const response = await routes[sessionId ? 'session' : name][method](request, { params: Promise.resolve({ sessionId }) });
    const result = await response.json();
    ids.profile = result.profile?.id ?? ids.profile;
    ids.session = result.sessionId ?? ids.session;
    out.push({ status: response.status, body: result });
  } catch {
    out.push({ status: 500, body: {} }); // Next.js 會回 500
  }
}
process.stdout.write('\n' + JSON.stringify(out) + '\n', () => process.exit(0));
