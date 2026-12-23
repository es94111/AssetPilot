// 用現行 Node 的登入程式處理同一批輸入，讓 internal/auth 的測試逐項比對。
// 從標準輸入讀取測資，結果寫到第一個參數指定的檔案。只能連到測試建立的拋棄式資料庫。
import { readFileSync, writeFileSync } from 'node:fs';

const input = JSON.parse(readFileSync(0, 'utf8'));
if (!/^\/ap_[0-9a-f]+_test$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只接受測試專用的資料庫');

const { initDB, queryOne } = await import('../../lib/db.ts');
await initDB();
Date.now = () => input.now; // 遷移完成後才固定時間

const fetched = [];
globalThis.fetch = async (url) => {
  fetched.push(String(url));
  return Response.json({ country: ' jp ' });
};

const { NextRequest, NextResponse } = await import('next/server');
const api = await import('../../lib/apiHelpers.ts');
const auth = await import('../../lib/auth.ts');
const login = await import('../../lib/loginHelpers.ts');
const session = await import('../../lib/sessionHelpers.ts');
const { safeOAuthReturnTo } = await import('../../lib/loginReturn.ts');

const pure = {
  device: (v) => login.describeDevice(v),
  email: (v) => [login.normalizeEmail(v), login.isValidEmail(v)],
  ips: (v) => login.parseIpAllowlist(v),
  emails: (v) => login.parseAllowedRegistrationEmails(v),
  match: ([email, list]) => login.matchAllowlist(email, login.parseAllowedRegistrationEmails(list)),
  theme: (v) => api.normalizeThemeMode(v),
  returnTo: (v) => safeOAuthReturnTo(v),
};
const guards = {
  user: (request) => api.requireAuth(request, { skipAutomaticProcessing: true }),
  admin: api.requireAdmin,
  super: api.requireSuperAdmin,
};
const out = { pure: {}, requests: [], sessions: [], audits: [], anyAge: [], fetched };
for (const [name, values] of Object.entries(input.pure ?? {})) out.pure[name] = values.map(pure[name]);

for (const { guard, method, headers } of input.requests ?? []) {
  const request = new NextRequest('http://localhost:3000/api/admin/reference', { method, headers });
  const result = await guards[guard](request);
  out.requests.push(
    result instanceof NextResponse
      ? { status: result.status, body: await result.json(), cookies: result.headers.getSetCookie() }
      : { status: 200, body: result, cookies: [] },
  );
}
for (const { userId, tokenVersion, headers } of input.sessions ?? []) {
  const created = session.createLoginSession(userId, tokenVersion, new Headers(headers));
  const response = api.setAuthCookie(NextResponse.json({}), created.token);
  out.sessions.push({
    token: created.token,
    cookies: response.headers.getSetCookie(),
    row: queryOne('SELECT * FROM login_sessions WHERE id = ?', [created.sessionId]),
  });
}
for (const { user, email, method, isSuccess, failureReason, headers } of input.audits ?? []) {
  const h = new Headers(headers);
  const record = login.recordLoginAudit(user, h, method);
  login.recordLoginAttempt({ user, email, headers: h, method, isSuccess, failureReason });
  await new Promise((resolve) => setTimeout(resolve, 20)); // 等背景的國家查詢寫回
  out.audits.push({
    record,
    audit: record && queryOne('SELECT * FROM login_audit_logs WHERE id = ?', [record.id]),
    attempt: queryOne('SELECT * FROM login_attempt_logs WHERE email = ?', [login.normalizeEmail(email || user?.email)]),
  });
}
for (const token of input.anyAge ?? []) {
  try {
    out.anyAge.push(auth.verifyToken(token, { ignoreExpiration: true }).sessionId);
  } catch {
    out.anyAge.push('');
  }
}
out.jwtKid = queryOne("SELECT kid FROM keyring_keys WHERE purpose = 'jwt' AND status = 'active'")?.kid ?? '';
writeFileSync(process.argv[2], JSON.stringify(out));
process.exit(0);
