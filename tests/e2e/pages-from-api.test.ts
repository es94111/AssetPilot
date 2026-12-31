// tests/e2e/pages-from-api.test.ts — 由瀏覽器向 API 取資料的頁面
//
// 每一頁都要能分辨載入中、成功、失敗與登入過期，任何情況都不能停在空白畫面，
// 切換帳本後也不能留下前一個帳本的內容。
import type { Page } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { createSharedLedger } from './support/api';
import { query, setAdminRole } from './support/db';
import { test, expect } from './support/fixtures';
import { createE2ETransaction, taipeiToday } from './support/testUser';

const MONTH = '2026-02';

type PageCase = {
  path: string;
  /** 這一頁主要內容來自哪一支 API。 */
  api: RegExp;
  ready: (page: Page) => ReturnType<Page['locator']>;
  admin?: boolean;
};

const PAGES: PageCase[] = [
  { path: `/dashboard?month=${MONTH}`, api: /\/api\/home\?/, ready: page => page.getByRole('link', { name: '支出 1,234' }) },
  { path: '/finance/info-board', api: /\/api\/reports\?include=infoBoard$/, ready: page => page.getByRole('table', { name: /每月收支$/ }) },
  { path: '/finance/goals', api: /\/api\/goals$/, ready: page => page.getByText('還沒有存錢目標') },
  { path: `/finance/reports?period=custom&from=${MONTH}-01&to=${MONTH}-28`, api: /\/api\/reports\?type=/, ready: page => page.getByTestId('report-total').getByText('1,234') },
  { path: '/finance/calendar', api: /\/api\/calendar\?/, ready: page => page.getByTestId('calendar-summary').getByText(/花了|還沒有收支/) },
  { path: '/settings/ledgers', api: /\/api\/ledgers$/, ready: page => page.locator('[data-ledger]').first() },
  { path: '/settings/account', api: /\/api\/auth\/me$/, ready: page => page.getByText(/@e2e\.assetpilot\.test$/).first() },
  { path: '/settings/admin', api: /\/api\/auth\/me$/, ready: page => page.getByRole('main').getByRole('list').getByRole('link', { name: /^登入紀錄/ }), admin: true },
];

const busy = (page: Page) => page.locator('#main-content [aria-busy="true"]');
const failedPanel = (page: Page) => page.getByRole('main').getByRole('alert').filter({ hasText: '暫時無法載入' });

for (const { path, api, ready, admin } of PAGES) {
  const name = path.split('?')[0];

  test.describe(name, () => {
    test.beforeEach(async ({ testUser }) => {
      await createE2ETransaction(testUser.id, { amount: 1234, date: path === '/finance/info-board' ? taipeiToday() : `${MONTH}-10` });
      if (admin) await setAdminRole(testUser.id, 'readonly');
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
      await panel.getByRole('button', { name: '再試一次' }).click();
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
  await expect(page.locator('[data-home="ready"]')).toBeVisible();
  await expect(busy(page)).toHaveCount(0);
  await query('UPDATE login_sessions SET revoked_at = $1 WHERE user_id = $2', [Date.now(), testUser.id]);
  await page.getByRole('navigation', { name: '主導覽列' }).getByRole('link', { name: '交易' }).click();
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
  // 電腦的標題疊在頂欄裡，不能蓋住提示。
  const title = await page.locator('.page-head-row').filter({ visible: true }).first().boundingBox();
  expect((await notice.boundingBox())!.y).toBeGreaterThanOrEqual(title!.y + title!.height);
  await expect(page.getByText('身分確認失敗仍可查看').filter({ visible: true }).first()).toBeVisible();
  await assertNoSeriousA11yViolations(page, testInfo, 'identity-notice');
  failing = false;
  await notice.getByRole('button', { name: '再試一次' }).click();
  await expect(notice).toHaveCount(0);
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
  await setAdminRole(testUser.id, 'super');
  let failing = true;
  await page.route('**/api/auth/me', route => failing ? route.fulfill({ status: 500, json: {} }) : route.continue());
  await page.goto('/settings/export');
  const panel = failedPanel(page);
  await expect(panel).toBeVisible();
  await expect(page.getByRole('heading', { name: '設定', level: 1 })).toBeVisible();
  failing = false;
  await panel.getByRole('button', { name: '再試一次' }).click();
  await expect(page.getByRole('heading', { name: /Restic/ }).first()).toBeVisible();
});

test('calendar opens on the user date and goals use the shared ledger date', async ({ authedPage: page, testUser }) => {
  // 太平洋兩側的日期一定不同，瀏覽器又在另一個時區，用錯任何一個都會被發現。
  const dateIn = (timeZone: string) => new Intl.DateTimeFormat('en-CA', { timeZone }).format(new Date());
  await query("UPDATE users SET timezone = 'Pacific/Pago_Pago' WHERE id = $1", [testUser.id]);
  const ledger = await createSharedLedger(page, 'E2E 時區帳本', 'Pacific/Kiritimati');
  try {
    const anchor = page.waitForRequest(/\/api\/calendar\?/);
    await page.goto('/finance/calendar');
    expect(new URL((await anchor).url()).searchParams.get('date')).toBe(dateIn('Pacific/Pago_Pago'));

    await page.goto('/finance/goals');
    await page.getByRole('combobox', { name: '目前帳本', exact: true }).selectOption(ledger.id);
    await page.getByRole('button', { name: '新增貸款' }).click();
    await expect(page.getByRole('dialog').getByLabel('第一次繳款日')).toHaveValue(dateIn('Pacific/Kiritimati'));
  } finally {
    await query('DELETE FROM financial_ledgers WHERE id = $1', [ledger.id]);
  }
});

test('switching ledgers replaces the previous ledger content on every page', async ({ authedPage: page, testUser }) => {
  test.setTimeout(60_000);
  const ledger = await createSharedLedger(page, 'E2E 切換帳本');
  const { dataOwner } = ledger;
  const date = taipeiToday();
  await createE2ETransaction(testUser.id, { amount: 1111, date, note: '個人' });
  await createE2ETransaction(dataOwner, { amount: 2222, date, note: '共享' });
  const goal = (user: string, name: string) => query(
    `INSERT INTO savings_goals (id, user_id, name, target_amount, target_date, start_date, account_id, category_id, created_at, updated_at)
     VALUES ($1, $2, $3, 1000, '2030-01-01', '2026-01-01', '', '', 1, 1)`, [`${user}-goal`, user, name]);
  await goal(testUser.id, '個人旅遊');
  await goal(dataOwner, '共享旅遊');
  const active = page.getByRole('combobox', { name: '目前帳本', exact: true });
  const personal = `personal:${testUser.id}`;
  try {
    for (const [path, before, after] of [
      [`/dashboard?month=${date.slice(0, 7)}`, '1,111', '2,222'],
      [`/finance/reports?period=custom&from=${date}&to=${date}`, '1,111', '2,222'],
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
    const board = page.getByRole('table', { name: /每月收支$/ });
    await expect(board.getByText('1,111').first()).toBeVisible();
    await expect(board.getByText('2,222')).toHaveCount(0);
  } finally {
    for (const user of [testUser.id, dataOwner]) {
      for (const table of ['savings_goals', 'transactions']) await query(`DELETE FROM ${table} WHERE user_id = $1`, [user]);
    }
    await query('DELETE FROM financial_ledgers WHERE id = $1', [ledger.id]);
  }
});
