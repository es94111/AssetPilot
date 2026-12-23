// lib/serverAuth.ts - Next.js App Router server-side auth helpers
import { cookies } from 'next/headers';
import { redirect } from 'next/navigation';
import { safeOAuthReturnTo } from './loginReturn';
import { verifyToken } from './auth';
import { queryOne } from './db';
import { verifyLoginSession } from './sessionHelpers';

export interface ServerUser {
  id: string;
  email: string;
  displayName: string;
  isAdmin: boolean;
  isSuperAdmin: boolean;
  themeMode: string;
  timezone: string;
}

interface TokenPayload {
  userId?: string;
  tokenVersion?: number;
  sessionId?: string;
}

interface UserRow {
  id: string;
  email: string;
  display_name: string;
  is_admin: number | null;
  admin_role: string | null;
  theme_mode: string | null;
  timezone: string | null;
  token_version: number | null;
}

function asUserRow(row: Record<string, string | number | null> | null): UserRow | null {
  return row as unknown as UserRow | null;
}

/**
 * 共用帳本管理頁：未登入時記住邀請代碼，登入後才能回到同一份邀請。
 * 邀請內容由瀏覽器端的元件自己從網址讀取。
 */
export async function requireLedgerSettingsAuth(
  searchParams: Promise<{ invite?: string | string[] }>,
): Promise<ServerUser> {
  const { invite } = await searchParams;
  const requested = Array.isArray(invite) ? invite[0] : invite;
  const token = requested && /^[a-f0-9]{64}$/i.test(requested) ? requested.toLowerCase() : '';
  return requireServerAuth(token ? `/settings/ledgers?invite=${token}` : '/settings/ledgers');
}

/**
 * Validate authToken cookie, redirecting to /login on failure.
 */
export async function requireServerAuth(returnTo?: string): Promise<ServerUser> {
  const safeReturnTo = safeOAuthReturnTo(returnTo);
  const loginUrl = safeReturnTo
    ? `/login?returnTo=${encodeURIComponent(safeReturnTo)}`
    : '/login';
  const cookieStore = await cookies();
  const token = cookieStore.get('authToken')?.value;
  if (!token) redirect(loginUrl);
  let userId: string;
  let tokenVersion: number;
  let sessionId = '';
  try {
    const d = verifyToken(token) as TokenPayload;
    userId = String(d.userId || '');
    tokenVersion = Number(d.tokenVersion) || 0;
    sessionId = d.sessionId ? String(d.sessionId) : '';
  } catch {
    redirect(loginUrl);
  }
  const user = asUserRow(queryOne(
    'SELECT id, email, display_name, is_admin, admin_role, theme_mode, timezone, token_version FROM users WHERE id = ?',
    [userId]
  ));
  if (!user) redirect(loginUrl);
  if (tokenVersion !== (Number(user.token_version) || 0)) redirect(loginUrl);
  if (!verifyLoginSession(userId, sessionId, token)) redirect(loginUrl);
  return {
    id: user.id,
    email: user.email,
    displayName: user.display_name,
    isAdmin: !!user.is_admin,
    isSuperAdmin: !!user.is_admin && String(user.admin_role || 'super').toLowerCase() !== 'readonly',
    themeMode: user.theme_mode || 'system',
    timezone: user.timezone || 'Asia/Taipei',
  };
}
