// tests/e2e/support/db.ts — 直接讀寫測試資料庫
//
// 只用來準備 API 做不到的狀態（例如管理員、登入過期）和核對寫入結果。
import { Pool } from 'pg';

let pool: Pool | undefined;

export async function query<Row extends Record<string, unknown>>(sql: string, params: unknown[] = []): Promise<Row[]> {
  pool ??= new Pool({ connectionString: process.env.DATABASE_URL, max: 2, allowExitOnIdle: true });
  return (await pool.query<Row>(sql, params)).rows;
}

export async function setAdminRole(userId: string, role: 'readonly' | 'super'): Promise<void> {
  await query('UPDATE users SET is_admin = 1, admin_role = $2 WHERE id = $1', [userId, role]);
}

/** 共享帳本的資料屬於另外建立的擁有者，不是登入的人。 */
export async function ledgerDataOwner(ledgerId: string): Promise<string | undefined> {
  const [ledger] = await query<{ data_owner_id: string }>('SELECT data_owner_id FROM financial_ledgers WHERE id = $1', [ledgerId]);
  return ledger?.data_owner_id;
}
