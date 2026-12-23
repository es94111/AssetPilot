import crypto from 'crypto';
import { signToken } from './auth';
import { getDB, queryAll, queryOne, saveDB } from './db';
import { describeDevice, getAppDeviceIdFromHeaders, getRequestIpFromHeaders, getUserAgentFromHeaders, uid } from './loginHelpers';

type HeadersLike = Headers | Record<string, string | undefined>;

export function hashToken(token: string): string {
  return crypto.createHash('sha256').update(token).digest('hex');
}

export function detectDeviceName(userAgent: string): string {
  const ua = String(userAgent || '');
  const platform = /iPad/i.test(ua) ? 'iPad'
    : /iPhone/i.test(ua) ? 'iPhone'
    : /Android/i.test(ua) ? 'Android'
    : /Windows/i.test(ua) ? 'Windows'
    : /Macintosh|Mac OS X/i.test(ua) ? 'macOS'
    : /Linux/i.test(ua) ? 'Linux'
    : '未知裝置';
  const browser = /Edg\//i.test(ua) ? 'Edge'
    : /Chrome\//i.test(ua) && !/Chromium/i.test(ua) ? 'Chrome'
    : /Firefox\//i.test(ua) ? 'Firefox'
    : /Safari\//i.test(ua) && !/Chrome\//i.test(ua) ? 'Safari'
    : '';
  return browser ? `${platform} / ${browser}` : platform;
}

export function getTokenExpiresAt(token: string): number {
  const payload = token.split('.')[1] || '';
  try {
    const decoded = JSON.parse(Buffer.from(payload, 'base64url').toString('utf8'));
    return Number(decoded?.exp || 0) * 1000 || 0;
  } catch {
    return 0;
  }
}

/**
 * loginAt 只在把既有的登入交給另一個裝置時傳入，是原本登入的時間。交接時沒有再驗證身分，
 * 若算成剛登入，偷到舊登入的人就能繞過重新驗證。
 */
export function createLoginSession(userId: string, tokenVersion: number, headers: HeadersLike, loginAt = Date.now()): { token: string; sessionId: string } {
  const sessionId = uid();
  const appDeviceId = getAppDeviceIdFromHeaders(headers);
  const token = signToken(userId, tokenVersion, sessionId, !!appDeviceId);
  const userAgent = getUserAgentFromHeaders(headers);
  const now = Date.now();
  getDB().run(
    `INSERT INTO login_sessions (id, user_id, token_hash, device_name, ip_address, user_agent, device_id, login_at, last_seen_at, expires_at, revoked_at)
     VALUES (?,?,?,?,?,?,?,?,?,?,0)`,
    [sessionId, userId, hashToken(token), describeDevice(userAgent) || detectDeviceName(userAgent), getRequestIpFromHeaders(headers), userAgent, appDeviceId, loginAt, now, getTokenExpiresAt(token)]
  );
  saveDB();
  return { token, sessionId };
}

// A stolen/leaked session token would otherwise stay replayable for the full
// absolute expiry (7d browser / up to 90d app) regardless of activity. Idle
// timeout adds a second, activity-based expiry on top of that. last_seen_at
// is only written when it's stale by more than the throttle window, so this
// does not add a DB write to every authenticated request.
const SESSION_IDLE_TIMEOUT_MS =
  (Number(process.env.SESSION_IDLE_TIMEOUT_DAYS) || 14) * 24 * 60 * 60 * 1000;
const LAST_SEEN_UPDATE_THROTTLE_MS = 5 * 60 * 1000;

export function isLoginSessionFresh(row: { expires_at?: unknown; last_seen_at?: unknown }, now = Date.now()): boolean {
  const lastSeenAt = Number(row.last_seen_at) || 0;
  return !(row.expires_at && Number(row.expires_at) <= now)
    && !(lastSeenAt && now - lastSeenAt > SESSION_IDLE_TIMEOUT_MS);
}

export function verifyLoginSession(userId: string, sessionId: string | undefined, token: string): boolean {
  if (!sessionId) return false;
  const row = queryOne('SELECT token_hash, expires_at, last_seen_at FROM login_sessions WHERE id = ? AND user_id = ? AND revoked_at = 0', [sessionId, userId]);
  const now = Date.now();
  if (!row || !isLoginSessionFresh(row, now)) return false;
  const lastSeenAt = Number(row.last_seen_at) || 0;

  if (String(row.token_hash || '') !== hashToken(token)) return false;

  if (!lastSeenAt || (now - lastSeenAt) > LAST_SEEN_UPDATE_THROTTLE_MS) {
    getDB().run('UPDATE login_sessions SET last_seen_at = ? WHERE id = ?', [now, sessionId]);
    saveDB();
  }
  return true;
}

/** 這次登入的時間，已經撤銷或不存在時是 null。 */
export function getLoginStartedAt(userId: string, sessionId: string): number | null {
  const row = queryOne('SELECT login_at FROM login_sessions WHERE id = ? AND user_id = ? AND revoked_at = 0', [sessionId, userId]);
  return row ? Number(row.login_at) || 0 : null;
}

/** 這次登入是不是還沒有被撤銷。登入檢查之後才發出憑證的地方，用它再確認一次。 */
export function isLoginSessionActive(userId: string, sessionId: string | undefined): boolean {
  return !!sessionId && !!queryOne('SELECT id FROM login_sessions WHERE id = ? AND user_id = ? AND revoked_at = 0', [sessionId, userId]);
}

export function listLoginSessions(userId: string, currentSessionId?: string) {
  const rows = queryAll(
    `SELECT id, device_name, ip_address, login_at, device_id FROM login_sessions
     WHERE user_id = ? AND revoked_at = 0 AND (expires_at = 0 OR expires_at > ?)
     ORDER BY login_at DESC`,
    [userId, Date.now()]
  );
  return rows.map(row => ({
    id: String(row.id || ''),
    deviceName: String(row.device_name || '未知裝置'),
    loginAt: Number(row.login_at) || 0,
    ipAddress: String(row.ip_address || 'unknown'),
    deviceId: String(row.device_id || ''),
    isCurrent: String(row.id || '') === String(currentSessionId || ''),
  }));
}

export function revokeLoginSession(userId: string, sessionId: string): boolean {
  const existing = queryOne('SELECT id FROM login_sessions WHERE id = ? AND user_id = ? AND revoked_at = 0', [sessionId, userId]);
  if (!existing) return false;
  getDB().run('UPDATE login_sessions SET revoked_at = ? WHERE id = ? AND user_id = ? AND revoked_at = 0', [Date.now(), sessionId, userId]);
  saveDB();
  return true;
}

export function revokeAllLoginSessions(userId: string): void {
  getDB().run('UPDATE login_sessions SET revoked_at = ? WHERE user_id = ? AND revoked_at = 0', [Date.now(), userId]);
  saveDB();
}
