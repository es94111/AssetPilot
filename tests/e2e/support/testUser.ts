// tests/e2e/support/testUser.ts — E2E 測試使用者與資料
//
// 一般使用者只能透過 Google／Apple／Passkey 登入，無法在自動化測試中重現，
// 因此由 server/cmd/testkit 直接寫入 PostgreSQL，並用伺服器相同的 JWT_SECRET 簽發登入憑證，
// 再由 Playwright 以 context.addCookies() 注入瀏覽器，等效於「已登入」狀態。
// 全程不呼叫任何第三方 OAuth provider，亦不需要任何正式環境密鑰。
import { execFile } from 'node:child_process';
import path from 'node:path';

/** 由 setup.ts 在測試開始前編譯。 */
export const TESTKIT = path.resolve('.next', 'go', process.platform === 'win32' ? 'testkit.exe' : 'testkit');

export interface E2ETestUser {
  id: string;
  email: string;
  displayName: string;
  /** 已簽署的 authToken JWT；可直接設為同名 cookie 使用。 */
  token: string;
}

function testkit<Result>(args: string[], input?: unknown): Promise<Result> {
  return new Promise((resolve, reject) => {
    const child = execFile(TESTKIT, args, {
      env: { ...process.env, TEST_DATABASE_URL: process.env.DATABASE_URL },
    }, (error, stdout, stderr) => {
      if (error) reject(new Error(`testkit ${args[0]} 失敗：${stderr || error.message}`));
      else resolve(JSON.parse(stdout) as Result);
    });
    child.stdin?.on('error', () => {}); // 不用讀輸入的指令可能先結束
    child.stdin?.end(input === undefined ? '' : JSON.stringify(input));
  });
}

/**
 * 建立一個全新、彼此獨立的測試使用者（含預設分類／現金帳戶／股票設定等）。
 * 每個使用者 id 皆以 `e2e_` 為前綴並帶隨機亂碼，測試之間不會互相影響，
 * 可放心並行執行。
 */
export function createE2ETestUser(options: { displayName?: string } = {}): Promise<E2ETestUser> {
  return testkit(['create-user', '-display-name', options.displayName ?? '']);
}

/**
 * 直接在 DB 建立一檔股票（不經過 UI／外部報價 API），供持股相關測試使用，
 * 避免依賴 TWSE／Yahoo Finance 等外部服務的可用性。
 */
export function createE2EStock(
  userId: string,
  options: { symbol?: string; name?: string; market?: 'TW' | 'US' } = {},
): Promise<{ id: string; symbol: string; name: string }> {
  return testkit(['seed-stock', '-user', userId, '-symbol', options.symbol ?? '', '-name', options.name ?? '', '-market', options.market ?? '']);
}

export function createE2EExpenseCategory(userId: string, name: string, parentId = ''): Promise<string> {
  return createE2ECategory(userId, name, 'expense', parentId);
}

export function createE2EIncomeCategory(userId: string, name: string, parentId = ''): Promise<string> {
  return createE2ECategory(userId, name, 'income', parentId);
}

async function createE2ECategory(
  userId: string,
  name: string,
  type: 'income' | 'expense',
  parentId: string,
): Promise<string> {
  const { id } = await testkit<{ id: string }>(['seed-category', '-user', userId, '-name', name, '-type', type, '-parent', parentId]);
  return id;
}

// 測試帳本預設台北時區。用 UTC 寫入時，月初前八小時的資料會落在上個月。
export function taipeiToday(): string {
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Taipei' }).format(new Date());
}

/**
 * 直接在 DB 建立一筆交易，供報表／匯出等不需要重複測試「新增交易」流程的
 * 情境快速準備資料。
 */
export async function createE2ETransaction(
  userId: string,
  options: {
    type?: 'income' | 'expense' | 'transfer_in' | 'transfer_out';
    amount?: number;
    currency?: string;
    originalAmount?: number;
    date?: string;
    note?: string;
    categoryId?: string;
    excludeFromStats?: boolean;
  },
): Promise<string> {
  const { ids } = await testkit<{ ids: string[] }>(['seed-transactions', '-user', userId], [{ ...options, date: options.date ?? taipeiToday() }]);
  return ids[0];
}

/** 替測試使用者再登入一次，回傳新的 authToken。 */
export async function createE2ELogin(userId: string): Promise<string> {
  const { token } = await testkit<{ token: string }>(['login', '-user', userId]);
  return token;
}

/** 讓所有登入看起來是十分鐘以前，用來測試需要重新驗證身分的流程。 */
export async function ageE2ELogins(userId: string): Promise<void> {
  await testkit(['age-logins', '-user', userId]);
}

export async function countE2EPasskeys(userId: string): Promise<number> {
  const { count } = await testkit<{ count: number }>(['count-passkeys', '-user', userId]);
  return count;
}

/** 刪除測試使用者與其所有關聯資料（best-effort；每個 table 失敗不影響其他 table）。 */
export async function deleteE2ETestUser(userId: string): Promise<void> {
  await testkit(['cleanup', '-user', userId]);
}
