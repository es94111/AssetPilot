// 用現行 Node 程式核發、驗證 MCP 憑證，並回應同一批 OAuth 請求，讓 internal/mcpauth 的測試比對。
// 從標準輸入讀取工作清單，結果寫到第一個參數指定的檔案。只能連到測試建立的拋棄式資料庫。
import { readFileSync, writeFileSync } from 'node:fs';

const input = JSON.parse(readFileSync(0, 'utf8'));
if (!/^\/ap_[0-9a-f]+_test$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只接受測試專用的資料庫');

const { initDB } = await import('../../lib/db.ts');
await initDB();

const { NextRequest } = await import('next/server');
const personal = await import('../../lib/mcpAuth.ts');
const oauth = await import('../../lib/mcpOAuth.ts');
const routes = {
  '/api/oauth/register': await import('../../app/api/oauth/register/route.ts'),
  '/api/oauth/token': await import('../../app/api/oauth/token/route.ts'),
  '/api/oauth/revoke': await import('../../app/api/oauth/revoke/route.ts'),
  '/.well-known/oauth-authorization-server': await import('../../app/.well-known/oauth-authorization-server/route.ts'),
  '/.well-known/oauth-protected-resource': await import('../../app/.well-known/oauth-protected-resource/route.ts'),
  '/.well-known/oauth-protected-resource/api/mcp': await import('../../app/.well-known/oauth-protected-resource/api/mcp/route.ts'),
};
const resource = process.env.APP_URL + '/api/mcp';

const actions = {
  credential: ({ userId, name, expiresAt, allowCreate, revoke }) => {
    const created = personal.createMcpCredential(userId, name, expiresAt || 0);
    if (allowCreate) personal.setMcpCredentialAllowCreate(userId, created.id, true);
    if (revoke) personal.revokeMcpCredential(userId, created.id);
    return { ...created, listed: personal.listMcpCredentials(userId).map(personal.serializeCredential).find((c) => c.id === created.id) };
  },
  register: ({ metadata }) => oauth.serializeRegisteredClient(oauth.registerMcpOAuthClient(metadata)),
  code: async ({ clientId, userId, redirectUri, challenge }) => oauth.issueMcpAuthorizationCode({
    userId, client: await oauth.getMcpOAuthClient(clientId), redirectUri, codeChallenge: challenge, scopes: ['mcp:read'], resource,
  }),
  allow: ({ clientId, userId }) => oauth.setMcpOAuthConnectionAllowCreate(userId, clientId, true),
  verify: ({ token }) => token.startsWith('ap_mcp_oauth_') ? oauth.verifyMcpOAuthAccessToken(token, resource) : personal.verifyMcpToken(token),
  request: async ({ method, path, headers, body }) => {
    const response = await routes[path][method](new NextRequest('http://localhost:3000' + path, { method, headers, body }));
    return { status: response.status, headers: Object.fromEntries(response.headers), body: await response.text() };
  },
};
const out = [];
for (const step of input) out.push(await actions[step.do](step));
writeFileSync(process.argv[2], JSON.stringify(out));
process.exit(0);
