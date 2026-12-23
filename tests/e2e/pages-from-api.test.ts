// tests/e2e/pages-from-api.test.ts — 由瀏覽器向 API 取資料的頁面
//
// 每一頁都要能分辨載入中、成功、失敗與登入過期，任何情況都不能停在空白畫面，
// 切換帳本後也不能留下前一個帳本的內容。
import type { Page } from '@playwright/test';
import { getDB, queryOne } from '../../lib/db';
import { createSharedLedger } from '../../lib/ledgerCore';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { test, expect } from './support/fixtures';
import { createE2ETransaction } from './support/testUser';

const MONTH = '2026-02';

type PageCase = {
  path: string;
  /** 這一頁主要內容來自哪一支 API。 */
  api: RegExp;
  ready: (page: Page) => ReturnType<Page['locator']>;
  admin?: boolean;
};

const PAGES: PageCase[] = [
  { path: `/dashboard?month=${MONTH}`, api: /\/api\/dashboard\?/, ready: page => page.getByRole('link', { name: '支出 NT$ 1,234' }) },
  { path: '/finance/info-board', api: /\/api\/reports\?include=infoBoard$/, ready: page => page.getByRole('region', { name: '滿月資訊版年度月表' }) },
  { path: '/finance/goals', api: /\/api\/goals$/, ready: page => page.getByText('尚未建立儲蓄目標') },
  { path: `/finance/reports?period=custom&from=${MONTH}-01&to=${MONTH}-28`, api: /\/api\/reports\?type=/, ready: page => page.getByText('NT$ 1,234').first() },
  { path: '/finance/calendar', api: /\/api\/calendar\?/, ready: page => page.getByRole('heading', { name: /\d{4}年\d+月\d+日/ }) },
  { path: '/settings/ledgers', api: /\/api\/ledgers$/, ready: page => page.locator('#ledger-select') },
  { path: '/settings/account', api: /\/api\/auth\/me$/, ready: page => page.getByText(/@e2e\.assetpilot\.test$/).first() },
  { path: '/settings/admin', api: /\/api\/auth\/me$/, ready: page => page.getByRole('button', { name: '登入稽核', exact: true }), admin: true },
];

const busy = (page: Page) => page.locator('#main-content [aria-busy="true"]');
const failedPanel = (page: Page) => page.getByRole('main').getByRole('alert').filter({ hasText: '暫時無法載入' });

for (const { path, api, ready, admin } of PAGES) {
  const name = path.split('?')[0];

  test.describe(name, () => {
    test.beforeEach(async ({ testUser }) => {
      await createE2ETransaction(testUser.id, { amount: 1234, date: `${MONTH}-10` });
      if (admin) getDB().run("UPDATE users SET is_admin = 1, admin_role = 'readonly' WHERE id = ?", [testUser.id]);
    });

    test('shows a loading state, then the data', async ({ authedPage: page }) => {
      let release = () => {};
      const held = new Promise<void>(resolve => { release = resolve; });
      await page.route(api, async route => { await held; await route.continue(); });
      await page.goto(path);
      await expect(busy(page).first()).toBeVisible();
      release();
      await expect(ready(page)).toBeVisible();
      await expect(busy(page)).toHaveCount(0);
    });

    test('explains a failed request and recovers after retry', async ({ authedPage: page }) => {
      let failing = true;
      await page.route(api, route => failing ? route.fulfill({ status: 500, json: { error: '內部錯誤' } }) : route.continue());
      await page.goto(path);
      const panel = failedPanel(page).first();
      await expect(panel).toBeVisible();
      await expect(ready(page)).toHaveCount(0);
      failing = false;
      await panel.getByRole('button', { name: '重試' }).click();
      await expect(ready(page)).toBeVisible();
      await expect(failedPanel(page)).toHaveCount(0);
    });

    test('returns to login when the session has expired', async ({ authedPage: page }) => {
      await page.route(api, route => route.fulfill({ status: 401, json: { error: '登入已失效，請重新登入' } }));
      await page.goto(path);
      await expect(page).toHaveURL(/\/login(\?|$)/);
      await expect(page.getByRole('button', { name: '使用 Passkey 登入' })).toBeVisible();
    });
  });
}

test('an expired session keeps the ledger invitation for after login', async ({ authedPage: page }) => {
  const invite = 'a'.repeat(64);
  await page.route('**/api/users/me', route => route.fulfill({ status: 401, json: {} }));
  await page.goto(`/settings/ledgers?invite=${invite}`);
  await expect(page).toHaveURL(url => url.pathname === '/login'
    && url.searchParams.get('returnTo') === `/settings/ledgers?invite=${invite}`);
});

test('moving between pages after the session is revoked returns to login', async ({ authedPage: page, testUser }) => {
  await page.goto('/dashboard');
  await expect(page.locator('.dashboard-hero')).toBeVisible();
  await expect(busy(page)).toHaveCount(0);
  getDB().run('UPDATE login_sessions SET revoked_at = ? WHERE user_id = ?', [Date.now(), testUser.id]);
  await page.getByRole('navigation', { name: '主導覽列' }).getByRole('link', { name: '記帳' }).click();
  await expect(page).toHaveURL(/\/login$/);
  await expect(page.getByRole('button', { name: '使用 Passkey 登入' })).toBeVisible();
});

test('an unverified identity pauses offline sync but keeps the page usable', async ({ authedPage: page, testUser }, testInfo) => {
  await createE2ETransaction(testUser.id, { note: '身分確認失敗仍可查看' });
  let failing = true;
  await page.route('**/api/users/me', route => failing ? route.fulfill({ status: 503, json: {} }) : route.continue());
  await page.goto('/finance/transactions');
  const notice = page.getByRole('alert').filter({ hasText: '無法確認登入身分' });
  await expect(notice).toBeVisible();
  await expect(page.getByText('身分確認失敗仍可查看').filter({ visible: true }).first()).toBeVisible();
  await expect(page.getByRole('button', { name: '編輯常用導覽' }).first()).toBeDisabled();
  await assertNoSeriousA11yViolations(page, testInfo, 'identity-notice');
  failing = false;
  await notice.getByRole('button', { name: '重試' }).click();
  await expect(notice).toHaveCount(0);
  await expect(page.getByRole('button', { name: '編輯常用導覽' }).first()).toBeEnabled();
});

test('non-admin users see why the admin page is unavailable', async ({ authedPage: page }, testInfo) => {
  const adminRequests: string[] = [];
  page.on('request', request => { if (request.url().includes('/api/admin/')) adminRequests.push(request.url()); });
  await page.goto('/settings/admin');
  await expect(page.getByRole('alert').filter({ hasText: '沒有權限' })).toBeVisible();
  await expect(page.getByRole('main').getByRole('link', { name: '回到首頁' })).toBeVisible();
  await assertNoSeriousA11yViolations(page, testInfo, 'admin-forbidden');
  expect(adminRequests).toHaveLength(0);
});

test('export keeps personal tools available when the admin role cannot be read', async ({ authedPage: page, testUser }) => {
  getDB().run("UPDATE users SET is_admin = 1, admin_role = 'super' WHERE id = ?", [testUser.id]);
  let failing = true;
  await page.route('**/api/auth/me', route => failing ? route.fulfill({ status: 500, json: {} }) : route.continue());
  await page.goto('/settings/export');
  const panel = failedPanel(page);
  await expect(panel).toBeVisible();
  await expect(page.getByRole('heading', { name: '資料匯出匯入' }).first()).toBeVisible();
  failing = false;
  await panel.getByRole('button', { name: '重試' }).click();
  await expect(page.getByRole('heading', { name: /Restic/ }).first()).toBeVisible();
});

test('calendar opens on the user date and goals use the shared ledger date', async ({ authedPage: page, testUser }) => {
  // 太平洋兩側的日期一定不同，瀏覽器又在另一個時區，用錯任何一個都會被發現。
  const dateIn = (timeZone: string) => new Intl.DateTimeFormat('en-CA', { timeZone }).format(new Date());
  getDB().run("UPDATE users SET timezone = 'Pacific/Pago_Pago' WHERE id = ?", [testUser.id]);
  const ledger = createSharedLedger(testUser.id, 'E2E 時區帳本', 'Pacific/Kiritimati');
  try {
    const anchor = page.waitForRequest(/\/api\/calendar\?/);
    await page.goto('/finance/calendar');
    expect(new URL((await anchor).url()).searchParams.get('date')).toBe(dateIn('Pacific/Pago_Pago'));

    await page.goto('/finance/goals');
    await page.getByRole('combobox', { name: '目前帳本', exact: true }).selectOption(ledger.id);
    await page.getByRole('button', { name: '新增還款計畫' }).click();
    await expect(page.getByRole('dialog').getByLabel('首次應繳日 *')).toHaveValue(dateIn('Pacific/Kiritimati'));
  } finally {
    getDB().run('DELETE FROM financial_ledgers WHERE id = ?', [ledger.id]);
  }
});

test('switching ledgers replaces the previous ledger content on every page', async ({ authedPage: page, testUser }) => {
  test.setTimeout(60_000);
  const ledger = createSharedLedger(testUser.id, 'E2E 切換帳本');
  const dataOwner = String(queryOne('SELECT data_owner_id FROM financial_ledgers WHERE id = ?', [ledger.id])?.data_owner_id);
  const date = `${MONTH}-10`;
  await createE2ETransaction(testUser.id, { amount: 1111, date, note: '個人' });
  await createE2ETransaction(dataOwner, { amount: 2222, date, note: '共享' });
  const goal = (user: string, name: string) => getDB().run(
    `INSERT INTO savings_goals (id, user_id, name, target_amount, target_date, start_date, account_id, category_id, created_at, updated_at)
     VALUES (?, ?, ?, 1000, '2030-01-01', '2026-01-01', '', '', 1, 1)`, [`${user}-goal`, user, name]);
  goal(testUser.id, '個人旅遊');
  goal(dataOwner, '共享旅遊');
  const active = page.getByRole('combobox', { name: '目前帳本', exact: true });
  const personal = `personal:${testUser.id}`;
  try {
    for (const [path, before, after] of [
      [`/dashboard?month=${MONTH}`, 'NT$ 1,111', 'NT$ 2,222'],
      [`/finance/reports?period=custom&from=${date}&to=${date}`, 'NT$ 1,111', 'NT$ 2,222'],
      ['/finance/goals', '個人旅遊', '共享旅遊'],
    ]) {
      await page.goto(path);
      await expect(active).toHaveValue(personal);
      await expect(page.getByRole('main').getByText(before).first()).toBeVisible();
      await active.selectOption(ledger.id);
      await expect(page.getByRole('main').getByText(after).first()).toBeVisible();
      await expect(page.getByRole('main').getByText(before)).toHaveCount(0);
      await active.selectOption(personal);
      await expect(page.getByRole('main').getByText(before).first()).toBeVisible();
      await expect(page.getByRole('main').getByText(after)).toHaveCount(0);
    }

    // 資訊看板固定是個人資料，選了共享帳本也不能混入。
    await active.selectOption(ledger.id);
    await expect(active).toHaveValue(ledger.id);
    await page.goto('/finance/info-board');
    const board = page.getByRole('region', { name: '滿月資訊版年度月表' });
    await expect(board.getByText('1,111').first()).toBeVisible();
    await expect(board.getByText('2,222')).toHaveCount(0);
  } finally {
    for (const user of [testUser.id, dataOwner]) {
      for (const table of ['savings_goals', 'transactions']) getDB().run(`DELETE FROM ${table} WHERE user_id = ?`, [user]);
    }
    getDB().run('DELETE FROM financial_ledgers WHERE id = ?', [ledger.id]);
  }
});
