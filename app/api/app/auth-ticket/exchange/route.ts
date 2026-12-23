import { NextResponse, type NextRequest } from 'next/server';
import { queryOne } from '../../../../../lib/db';
import { setAuthCookie, formatUser, isActiveUserFlag } from '../../../../../lib/apiHelpers';
import { consumeAppAuthTicket } from '../../../../../lib/appAuthTicket';
import { createLoginSession, getLoginStartedAt } from '../../../../../lib/sessionHelpers';
import { recordLoginAudit, recordLoginAttempt } from '../../../../../lib/loginHelpers';
import { isSignInOriginAllowed } from '../../../../../lib/originPolicy';

export async function POST(request: NextRequest) {
  // 僅接受 JSON 內容（阻斷 HTML 表單的 JSON-CSRF 載入；原生 App 亦使用
  // application/json）。原生 App 另外以 deviceNonce 綁定裝置實例。
  const contentType = String(request.headers.get('content-type') || '').toLowerCase();
  if (!contentType.includes('application/json')) {
    return NextResponse.json({ error: '不支援的請求格式' }, { status: 415 });
  }
  if (!isSignInOriginAllowed(request.headers)) {
    return NextResponse.json({ error: '不被信任的請求來源' }, { status: 403 });
  }
  const body = await request.json().catch(() => ({}));
  const entry = consumeAppAuthTicket(body.ticket, body.deviceNonce);
  if (!entry) {
    return NextResponse.json({ error: 'App 登入憑證已過期或無效' }, { status: 401 });
  }

  const user = queryOne('SELECT * FROM users WHERE id = ?', [entry.userId]);
  if (!user) return NextResponse.json({ error: '使用者不存在' }, { status: 401 });
  if (!isActiveUserFlag(user.is_active)) {
    return NextResponse.json({ error: '帳號已停用，請聯繫管理員' }, { status: 403 });
  }

  // 發出票券的登入已經撤銷（例如登出所有裝置、復原帳號），票券也跟著失效。
  const loginAt = getLoginStartedAt(entry.userId, entry.sessionId);
  if (loginAt === null) {
    return NextResponse.json({ error: 'App 登入憑證已過期或無效' }, { status: 401 });
  }

  const loginUser = { id: String(user.id), email: String(user.email || ''), is_admin: Number(user.is_admin) || 0 };
  const currentLogin = recordLoginAudit(loginUser, request.headers, 'passkey');
  recordLoginAttempt({ user: loginUser, email: loginUser.email, headers: request.headers, method: 'passkey', isSuccess: true });

  const { token } = createLoginSession(loginUser.id, Number(user.token_version) || 0, request.headers, loginAt);
  const response = NextResponse.json({ user: formatUser(user), currentLogin });
  return setAuthCookie(response, token);
}
