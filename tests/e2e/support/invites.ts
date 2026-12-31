// tests/e2e/support/invites.ts — 共用帳本與邀請的測試資料
//
// 帳本由擁有者呼叫 API 建立，才會有預設分類和「現金」帳戶。邀請直接寫進資料庫：權杖只出現在信裡，
// 測試伺服器沒有設定寄信，而且過期、快到期、很久以前寄的都要能準備。
import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { request } from '@playwright/test';
import { ledgerDataOwner, query } from './db';
import type { E2ETestUser } from './testUser';

export const HOUR = 3_600_000, DAY = 24 * HOUR;
type Role = 'editor' | 'viewer';

/** 以某個人的身分呼叫 API，不經過瀏覽器，也不影響瀏覽器裡登入的是誰。 */
export async function callAs<Result>(user: E2ETestUser, method: 'GET' | 'POST' | 'DELETE', path: string, data?: unknown): Promise<Result> {
  const origin = new URL(process.env.E2E_BASE_URL!).origin, [a, b] = randomBytes(2);
  const api = await request.newContext({ baseURL: origin, extraHTTPHeaders: { Cookie: `authToken=${user.token}`, Origin: origin, 'X-Forwarded-For': `198.18.${a}.${b}` } });
  try {
    const reply = await api.fetch(path, { method, data });
    if (!reply.ok()) throw new Error(`${method} ${path} 回應 ${reply.status()}：${await reply.text()}`);
    return await reply.json() as Result;
  } finally {
    await api.dispose();
  }
}

/** 證明過信箱是本人的，才看得到邀請的內容。用 Google 或 Apple 登入時由伺服器寫入，測試的登入不會經過。 */
export const confirmEmail = (user: E2ETestUser) => query('UPDATE users SET email_verified_at = 1 WHERE id = $1', [user.id]);

export async function openLedger(owner: E2ETestUser, name: string): Promise<{ id: string; name: string }> {
  const { id } = await callAs<{ id: string }>(owner, 'POST', '/api/ledgers', { name });
  return { id, name };
}
/** 帳本裡的資料屬於另外建立的擁有者，要一起刪，不然會留在資料庫裡。 */
export async function removeLedger(id: string) {
  const owner = await ledgerDataOwner(id);
  for (const table of ['transactions', 'accounts', 'categories']) await query(`DELETE FROM ${table} WHERE user_id = $1`, [owner]);
  await query('DELETE FROM financial_ledgers WHERE id = $1', [id]);
}
export const addMember = (ledgerId: string, user: E2ETestUser, role: Role, joinedAgo = 0) =>
  query('INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES ($1, $2, $3, $4)', [ledgerId, user.id, role, Date.now() - joinedAgo]);

export async function invite({ ledger, from, to, role = 'editor', expiresIn = 7 * DAY, sentAgo = 0 }: {
  ledger: { id: string }; from: E2ETestUser; to: string; role?: Role; expiresIn?: number; sentAgo?: number;
}): Promise<{ id: string; token: string }> {
  const id = randomUUID(), token = randomBytes(32).toString('hex'), now = Date.now();
  await query(
    'INSERT INTO ledger_invitations (id, ledger_id, email, role, token_hash, invited_by, created_at, expires_at) VALUES ($1, $2, $3, $4, $5, $6, $7, $8)',
    [id, ledger.id, to.toLowerCase(), role, createHash('sha256').update(token).digest('hex'), from.id, now - sentAgo, now + expiresIn]);
  return { id, token };
}
/** 對方拒絕、邀請的人收回，或時間過了。 */
export const settle = (id: string, change: 'declined' | 'revoked' | 'expired') => query({
  declined: 'UPDATE ledger_invitations SET declined_at = $2, revoked_at = $2 WHERE id = $1',
  revoked: 'UPDATE ledger_invitations SET revoked_at = $2 WHERE id = $1',
  expired: 'UPDATE ledger_invitations SET expires_at = $2::bigint - 1000 WHERE id = $1',
}[change], [id, Date.now()]);
/** 這本帳有誰，角色是什麼。 */
export const roles = async (ledgerId: string) => Object.fromEntries((await query<{ user_id: string; role: string }>('SELECT user_id, role FROM ledger_members WHERE ledger_id = $1', [ledgerId])).map((row) => [row.user_id, row.role]));
