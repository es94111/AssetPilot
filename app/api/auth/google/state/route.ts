import { NextResponse } from 'next/server';
import { requireAuth } from '@/lib/apiHelpers';
import { issueGoogleOAuthState } from '@/lib/googleOAuthState';
import { addMethodReauth, type Reauth } from '@/lib/reauth';

const GOOGLE_OAUTH_TXN_COOKIE = 'google_oauth_txn';
const GOOGLE_OAUTH_TXN_MAX_AGE_SEC = 600;

/** 發出登入用的 state，加上 ?purpose=link 時發出綁定用的，要先登入，並回答要不要重新驗證身分。 */
export async function GET(request: Request) {
  let link: Parameters<typeof issueGoogleOAuthState>[0];
  let reauth: Reauth | undefined;
  if (new URL(request.url).searchParams.get('purpose') === 'link') {
    const auth = await requireAuth(request, { skipAutomaticProcessing: true });
    if (auth instanceof NextResponse) return auth;
    reauth = addMethodReauth(auth);
    link = { userId: auth.actorUserId, sessionId: auth.sessionId || '', fresh: reauth === 'none' };
  }
  const { state, bindingToken } = issueGoogleOAuthState(link);
  // bindingToken is both set as an httpOnly cookie (consumed automatically by
  // the web login page's same-origin fetch back to /api/auth/google) and
  // returned in the JSON body (consumed explicitly by the mobile app, whose
  // HTTP client and in-app browser do not share a cookie jar). See
  // lib/googleOAuthState.ts for why this binding exists.
  const response = NextResponse.json({ state, bindingToken, reauth });
  response.headers.set('Cache-Control', 'no-store');
  response.cookies.set(GOOGLE_OAUTH_TXN_COOKIE, bindingToken, {
    httpOnly: true,
    secure: process.env.NODE_ENV === 'production',
    sameSite: 'lax',
    path: '/',
    maxAge: GOOGLE_OAUTH_TXN_MAX_AGE_SEC,
  });
  return response;
}
