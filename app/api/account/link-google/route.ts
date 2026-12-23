import { NextResponse } from 'next/server';
import { rejectRevokedLogin, requireAuth, type ApiAuthResult } from '../../../../lib/apiHelpers';
import { getDB, queryOne, saveDB } from '../../../../lib/db';
import { GOOGLE_EMAIL_UNVERIFIED, exchangeGoogleCode, isAllowedGoogleRedirectUri } from '../../../../lib/googleOAuth';
import { consumeGoogleOAuthStateEntry } from '../../../../lib/googleOAuthState';
import { rejectWithoutReauth } from '../../../../lib/reauth';

type Body = { credential?: unknown; code?: unknown; state?: unknown; redirect_uri?: unknown };
type Account = { googleId: string; email?: string; picture: string; emailVerified: boolean };

const reject = (status: number, error: string, code?: string) => NextResponse.json({ error, code }, { status });

/** 網頁送授權碼 code，App 送 ID token credential。 */
export async function POST(request: Request) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const body = (await request.json().catch(() => ({}))) as Body;
  if (!body.credential && !body.code) return reject(400, '缺少 Google 憑證');
  if (!process.env.GOOGLE_CLIENT_ID) return reject(400, 'Google SSO 未設定');

  try {
    const account = body.credential ? await fromCredential(body, auth, request.headers) : await fromCode(body, auth, request.headers);
    if (account instanceof NextResponse) return account;
    if (!account.emailVerified) return reject(403, GOOGLE_EMAIL_UNVERIFIED);

    // 向 Google 查證期間帳號可能已經復原，舊登入不能再加上登入方式。
    const revoked = rejectRevokedLogin(auth);
    if (revoked) return revoked;
    const existing = queryOne('SELECT id FROM users WHERE google_id = ? AND id != ?', [account.googleId, auth.actorUserId]);
    if (existing) return reject(400, '此 Google 帳號已被其他使用者綁定');

    const db = getDB();
    db.run("UPDATE users SET google_id = ?, avatar_url = ? WHERE id = ? AND COALESCE(google_id, '') IN ('', ?)",
      [account.googleId, account.picture, auth.actorUserId, account.googleId]);
    if (db.getRowsModified() === 0) return reject(409, '已綁定另一個 Google 帳號，請先解除綁定', 'google_already_linked');
    saveDB();
    return NextResponse.json({ success: true, googleEmail: account.email, avatarUrl: account.picture });
  } catch (e) {
    const message = e instanceof Error ? e.message : '未知錯誤';
    return reject(500, '綁定失敗：' + message);
  }
}

async function fromCode(body: Body, auth: ApiAuthResult, headers: Headers): Promise<Account | NextResponse> {
  if (!process.env.GOOGLE_CLIENT_SECRET) return reject(400, 'Google SSO 需設定 GOOGLE_CLIENT_SECRET');
  const redirectUri = String(body.redirect_uri || '').trim();
  if (!isAllowedGoogleRedirectUri(redirectUri)) {
    return reject(400, '這個網址不能用來綁定 Google，請聯絡管理員', 'invalid_redirect_uri');
  }
  // 登入用的、別人的、同一個人另一次登入的 state 都不能用。
  const link = consumeGoogleOAuthStateEntry(body.state)?.link;
  if (!link || link.userId !== auth.actorUserId || link.sessionId !== auth.sessionId) {
    return reject(400, 'Google 授權已失效，請重新操作', 'state_mismatch');
  }
  if (!link.fresh) {
    const denied = await rejectWithoutReauth(auth, body, headers);
    if (denied) return denied;
  }
  const result = await exchangeGoogleCode(String(body.code), redirectUri);
  // 網頁收到 401 會當成登入失效而離開頁面，這裡只是 Google 不接受授權碼。
  return 'profile' in result ? result.profile : reject(400, result.error);
}

async function fromCredential(body: Body, auth: ApiAuthResult, headers: Headers): Promise<Account | NextResponse> {
  const denied = await rejectWithoutReauth(auth, body, headers);
  if (denied) return denied;
  const response = await fetch(`https://oauth2.googleapis.com/tokeninfo?id_token=${encodeURIComponent(String(body.credential))}`);
  if (!response.ok) return reject(401, 'Google 憑證驗證失敗');
  const payload = await response.json();
  if (payload.aud !== process.env.GOOGLE_CLIENT_ID) return reject(401, 'Google 憑證 audience 不符');
  if (!payload.sub) return reject(401, 'Google 憑證驗證失敗');
  return {
    googleId: payload.sub,
    email: payload.email?.toLowerCase(),
    picture: payload.picture || '',
    emailVerified: String(payload.email_verified).toLowerCase() === 'true',
  };
}
