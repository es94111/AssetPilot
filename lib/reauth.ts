// lib/reauth.ts — 新增登入方式（Passkey、Google）與超級管理員的危險操作之前重新驗證身分。
//
// 偷到舊登入的人若能直接新增，就能換掉復原碼、刪掉本人的 Passkey，本人再也進不來。
import { NextResponse } from 'next/server';
import type { ApiAuthResult } from './apiHelpers';
import { RECOVERY_REAUTH_WINDOW_MS, isRecentLogin, verifyStepUpReauth } from './accountRecovery';
import { queryOne } from './db';

/** none 不必驗證；passkey 用既有的 Passkey 驗證；login 只有 Google，要重新登入。 */
export type Reauth = 'none' | 'passkey' | 'login';

/** 剛用 Passkey 重新驗證過的登入。更換復原碼與刪除帳號不適用，仍要各自驗證。 */
const verifiedSessions = new Map<string, number>();

type Actor = Pick<ApiAuthResult, 'actorUserId' | 'sessionId'>;

/**
 * 完全沒有有效登入方式的人沒有東西可以驗證，擋下來就再也登入不了，所以放行。
 * 已連結但伺服器沒有啟用的 Google 不算有效，和 removeAccountLoginMethod 相同。
 */
export function addMethodReauth(auth: Actor, now = Date.now()): Reauth {
  const sessionId = String(auth.sessionId || '');
  for (const [id, at] of verifiedSessions) if (now - at > RECOVERY_REAUTH_WINDOW_MS) verifiedSessions.delete(id);
  if (verifiedSessions.has(sessionId) || isRecentLogin(sessionId, now)) return 'none';
  if (queryOne('SELECT credential_id FROM passkey_credentials WHERE user_id = ? LIMIT 1', [auth.actorUserId])) return 'passkey';
  const google = queryOne('SELECT google_id FROM users WHERE id = ?', [auth.actorUserId])?.google_id;
  return google && process.env.GOOGLE_CLIENT_ID && process.env.GOOGLE_CLIENT_SECRET ? 'login' : 'none';
}

/** 需要驗證而 body 沒有附上有效的 Passkey 驗證時回傳拒絕的回應，通過時回傳 null。 */
export async function rejectWithoutReauth(auth: Actor, body: Record<string, unknown>, headers: Headers): Promise<NextResponse | null> {
  const reauth = addMethodReauth(auth);
  if (reauth === 'none') return null;
  const check = await verifyStepUpReauth(auth.actorUserId, auth.sessionId, body, headers);
  if (check.ok) {
    verifiedSessions.set(String(auth.sessionId || ''), Date.now());
    return null;
  }
  return NextResponse.json({ error: check.error, reauthRequired: true, reauth }, { status: check.status });
}
