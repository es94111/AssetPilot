// tests/e2e/session-switch.test.ts — 同一個瀏覽器換人登入（WEB-04、WEB-05）
import type { Page } from '@playwright/test';
import { query } from './support/db';
import { test, expect } from './support/fixtures';
import { createE2ETestUser, createE2ETransaction, deleteE2ETestUser } from './support/testUser';
import { pickAnyCategory, saveButton } from './support/transactionForm';

const transactionCount = async (userId: string) => {
  const [{ count }] = await query<{ count: number }>('SELECT COUNT(*)::int AS count FROM transactions WHERE user_id = $1', [userId]);
  return count;
};
const queueKeys = (page: Page) => page.evaluate(() =>
  Object.keys(localStorage).filter(key => key.startsWith('assetpilot.offlineQueue.') && !key.endsWith('.auth')));

/** 斷網時記一筆，資料只留在這個瀏覽器的佇列裡。 */
async function recordOffline(page: Page, userId: string) {
  await page.route('**/api/transactions', route => route.request().method() === 'POST' ? route.abort() : route.continue());
  await page.goto('/finance/transactions');
  const create = page.getByRole('banner').getByRole('button', { name: '記一筆', exact: true });
  await expect(create).toBeEnabled();
  await create.click();
  const form = page.getByRole('dialog', { name: '記一筆' });
  await form.locator('#transaction-amount').fill('987');
  await pickAnyCategory(form);
  await saveButton(form).click();
  await expect.poll(() => queueKeys(page)).toEqual([`assetpilot.offlineQueue.${userId}`]);
}

/** unsent 是還有幾筆沒送出去，登出前會先問一次。 */
async function signOut(page: Page, unsent = 0) {
  await page.goto('/settings/account');
  await page.getByRole('region', { name: '登出與刪除' }).getByRole('button', { name: '登出', exact: true }).click();
  if (unsent) await page.getByRole('dialog', { name: `還有 ${unsent} 筆帳沒有送出去` }).getByRole('button', { name: '登出', exact: true }).click();
  await expect(page).toHaveURL(/\/login$/);
}

test('offline records from the previous user never reach the next account', async ({ authedPage: page, testUser, baseURL }) => {
  test.setTimeout(60_000);
  const next = await createE2ETestUser();
  try {
    await recordOffline(page, testUser.id);
    await signOut(page, 1);
    await page.unroute('**/api/transactions');
    expect(await queueKeys(page)).toEqual([`assetpilot.offlineQueue.${testUser.id}`]);

    // 從現在起連線正常，任何補送都會真的寫進下一位使用者的帳號。
    const sent: string[] = [];
    page.on('request', request => {
      if (request.method() === 'POST' && new URL(request.url()).pathname.startsWith('/api/transactions')) sent.push(request.url());
    });
    let release = () => {};
    const held = new Promise<void>(resolve => { release = resolve; });
    await page.route('**/api/users/me', async route => { await held; await route.continue(); });
    await page.context().addCookies([{ name: 'authToken', value: next.token, url: baseURL }]);
    // 上一位選的帳本不在這一位的清單裡，頁面會自己重新載入一次。
    const reloaded = new Promise<void>((resolve) => { let loads = 0; page.on('load', () => { if (++loads === 2) resolve(); }); });
    await page.goto('/finance/transactions');
    await reloaded;
    await expect(page.getByRole('combobox', { name: '目前帳本', exact: true })).toHaveValue(`personal:${next.id}`);
    // 還不知道是誰的時候，恢復連線也不能送出。
    await page.evaluate(() => window.dispatchEvent(new Event('online')));
    await page.waitForTimeout(500);
    expect(sent).toHaveLength(0);

    release();
    await expect.poll(() => queueKeys(page)).toEqual([]);
    await page.evaluate(() => window.dispatchEvent(new Event('online')));
    await page.waitForTimeout(500);
    expect(sent).toHaveLength(0);
    expect(await transactionCount(next.id)).toBe(0);
  } finally {
    await deleteE2ETestUser(next.id);
  }
});

test('the same user gets offline records synced after identity is confirmed', async ({ authedPage: page, testUser }) => {
  // 對照組：確認身分後補送要照常運作，否則上一個測試通過也沒有意義。
  await recordOffline(page, testUser.id);
  await page.unroute('**/api/transactions');
  let release = () => {};
  const held = new Promise<void>(resolve => { release = resolve; });
  await page.route('**/api/users/me', async route => { await held; await route.continue(); });
  await page.reload();
  await expect(page.getByRole('combobox', { name: '目前帳本', exact: true })).toHaveValue(`personal:${testUser.id}`);
  await page.waitForTimeout(500);
  expect(await transactionCount(testUser.id)).toBe(0);
  release();
  await expect.poll(() => transactionCount(testUser.id)).toBe(1);
});

test('going back after signing out does not show the previous data', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { amount: 7654, date: '2026-02-10', note: '前一位的交易' });
  await page.goto('/dashboard?month=2026-02');
  await expect(page.getByText('7,654').first()).toBeVisible();
  await signOut(page);
  for (let step = 0; step < 2; step++) {
    await page.goBack();
    await expect(page).toHaveURL(/\/login(\?returnTo=%2Fsettings%2Faccount)?$/); // 登出是在帳號設定按的
    await expect(page.getByText('7,654')).toHaveCount(0);
    await expect(page.getByText(testUser.email)).toHaveCount(0);
  }
});

test('a page restored from the browser back cache loads again', async ({ authedPage: page }) => {
  await page.goto('/dashboard');
  await expect(page.locator('[data-home="ready"]')).toBeVisible();
  await page.evaluate(() => { (window as unknown as { restored: boolean }).restored = true; });
  const reloaded = page.waitForEvent('load');
  await page.evaluate(() => window.dispatchEvent(new PageTransitionEvent('pageshow', { persisted: true })));
  await reloaded;
  await expect(page.locator('[data-home="ready"]')).toBeVisible();
  expect(await page.evaluate(() => 'restored' in window)).toBe(false);
});

const ledger = (page: Page) => page.getByRole('combobox', { name: '目前帳本', exact: true });

test('signing in as someone else on another tab replaces what this tab shows', async ({ authedPage: page, testUser, baseURL }) => {
  const next = await createE2ETestUser();
  try {
    await page.goto('/finance/transactions');
    await expect(ledger(page)).toHaveValue(`personal:${testUser.id}`);
    await page.context().addCookies([{ name: 'authToken', value: next.token, url: baseURL }]);
    const other = await page.context().newPage();
    await other.goto('/dashboard');
    await expect(ledger(other)).toHaveValue(`personal:${next.id}`);
    await expect(ledger(page)).toHaveValue(`personal:${next.id}`);
    // 新的那一頁不會跟著重新載入，來回觸發。
    await expect(ledger(other)).toHaveValue(`personal:${next.id}`);
  } finally {
    await deleteE2ETestUser(next.id);
  }
});

test('signing in again as the same person on another tab keeps what is being typed here', async ({ authedPage: page, testUser }) => {
  await page.goto('/finance/transactions');
  await expect(ledger(page)).toHaveValue(`personal:${testUser.id}`);
  await page.getByRole('banner').getByRole('button', { name: '記一筆', exact: true }).click();
  const amount = page.getByRole('dialog', { name: '記一筆' }).locator('#transaction-amount');
  await amount.fill('321');
  const other = await page.context().newPage();
  await other.goto('/offline');
  // 登入頁登入成功後送出的訊號，和 LoginClient 的 enterApp 相同。
  const asked = page.waitForResponse('**/api/users/me');
  await other.evaluate(() => localStorage.setItem('assetpilot.offlineQueue.auth', JSON.stringify({ userId: null, nonce: 'again' })));
  await asked;
  await expect.poll(() => other.evaluate(() => JSON.parse(localStorage.getItem('assetpilot.offlineQueue.auth')!).userId)).toBe(testUser.id);
  await expect(amount).toHaveValue('321');
});

test('signing out on another tab takes this tab away from the data', async ({ authedPage: page, testUser }) => {
  await page.goto('/finance/transactions');
  await expect(ledger(page)).toHaveValue(`personal:${testUser.id}`);
  const other = await page.context().newPage();
  await signOut(other);
  await expect(page).toHaveURL(/\/login(\?|$)/);
});

test('a changed account is noticed on the next page even without a signal', async ({ authedPage: page, testUser, baseURL }) => {
  const next = await createE2ETestUser();
  try {
    await page.goto('/finance/transactions');
    await expect(ledger(page)).toHaveValue(`personal:${testUser.id}`);
    await page.waitForLoadState('networkidle');
    await page.context().addCookies([{ name: 'authToken', value: next.token, url: baseURL }]);
    await page.getByRole('navigation', { name: '主導覽列' }).getByRole('link', { name: '分析' }).click();
    await expect(page).toHaveURL(/\/finance\/reports$/);
    await expect(ledger(page)).toHaveValue(`personal:${next.id}`);
  } finally {
    await deleteE2ETestUser(next.id);
  }
});
