// tests/e2e/dashboard.test.ts — 首頁、「更多」頁與搜尋（issue #264）
// 以 tests/e2e/support/fixtures.ts 的 authedPage 注入可重現的已登入測試使用者，
// 不依賴任何正式環境登入憑證。
import type { Locator, Page } from '@playwright/test';
import { callApi, createSharedLedger } from './support/api';
import { query } from './support/db';
import { test, expect } from './support/fixtures';
import { createE2EExpenseCategory, createE2EIncomeCategory, createE2ETransaction } from './support/testUser';
import { pickAnyCategory, saveButton } from './support/transactionForm';
import { settled } from './support/motion';

const MONTH = '2026-02', DAY = `${MONTH}-10`;
const block = (page: Page, name: string) => page.getByRole('region', { name, exact: true });
const modules = (page: Page) => page.locator('[data-home-module]').evaluateAll(nodes => nodes.map(node => node.getAttribute('data-home-module')));
const ready = (page: Page) => expect(page.locator('[data-home="ready"]')).toBeVisible();

test('home shows the month totals and opens the transactions behind them', async ({ authedPage: page, testUser }) => {
  // 固定交易與查詢的月份，避免 CI 與帳本時區在跨月時取到不同資料。
  await createE2ETransaction(testUser.id, { type: 'income', amount: 50000, date: DAY, note: 'E2E 薪資' });
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 1200, date: DAY, note: 'E2E 午餐' });
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 600, date: DAY, note: '排除項', excludeFromStats: true });
  await createE2ETransaction(testUser.id, { type: 'transfer_in', amount: 900, date: DAY, note: '帳戶間轉入' });
  await createE2ETransaction(testUser.id, { type: 'transfer_out', amount: 900, date: DAY, note: '帳戶間轉出' });
  const stats = await page.request.get('/api/transactions?includedInStats=1');
  expect(stats.ok()).toBeTruthy();
  expect((await stats.json()).data.map((tx: { note: string }) => tx.note).sort()).toEqual(['E2E 午餐', 'E2E 薪資']);

  await page.goto(`/dashboard?month=${MONTH}`);
  await expect(page.getByRole('heading', { name: '首頁', level: 1 })).toBeVisible();
  // 過去的月份，主數字是那個月的結餘：50,000 − 1,200。
  await expect(page.getByRole('heading', { name: '2 月結餘', level: 2 })).toBeVisible();
  await expect(page.getByRole('main').getByText('NT$48,800')).toBeVisible();
  await expect(page.getByRole('link', { name: '收入 50,000' })).toBeVisible();
  await page.getByRole('link', { name: '支出 1,200' }).click();
  await expect(page.getByRole('row').filter({ hasText: 'E2E 午餐' })).toBeVisible();
  await expect(page.getByRole('row').filter({ hasText: '排除項' })).toHaveCount(0);
  const openFilters = page.getByRole('button', { name: '更多篩選' });
  await openFilters.click();
  const onlyStats = page.getByRole('switch', { name: '只看計入統計的' });
  const type = page.getByLabel('類型');
  await expect(type.locator('option[value="transfer"]')).toBeDisabled();
  await onlyStats.uncheck();
  await page.getByRole('button', { name: '套用', exact: true }).click();
  await expect(page.getByRole('row').filter({ hasText: '排除項' })).toBeVisible();
  await openFilters.click();
  await type.selectOption('transfer');
  await onlyStats.check();
  await expect(type).toHaveValue('');
});

test('home starts with the everyday modules and changes month from the header', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { amount: 321, date: DAY });
  await page.goto(`/dashboard?month=${MONTH}`);
  await ready(page);
  expect(await modules(page)).toEqual(['recent', 'spending', 'netWorth', 'upcoming', 'heatmap']);
  await page.getByRole('button', { name: '上個月' }).click();
  await expect(page).toHaveURL(/month=2026-01$/);
  await expect(page.getByRole('heading', { name: '1 月結餘', level: 2 })).toBeVisible();
  await expect(block(page, '最近交易').getByText('這個月沒有交易')).toBeVisible();
  await page.getByRole('button', { name: '回到本月' }).click();
  await expect(page).toHaveURL(/\/dashboard$/);
});

test('home never goes past this month and compares each category in words', async ({ authedPage: page, testUser }) => {
  const groceries = await createE2EExpenseCategory(testUser.id, 'E2E 買菜'), books = await createE2EExpenseCategory(testUser.id, 'E2E 書');
  await createE2ETransaction(testUser.id, { amount: 300, date: '2026-01-10', categoryId: groceries });
  await createE2ETransaction(testUser.id, { amount: 1300, date: DAY, categoryId: groceries });
  await createE2ETransaction(testUser.id, { amount: 80, date: DAY, categoryId: books });
  await page.goto(`/dashboard?month=${MONTH}`);
  const spending = block(page, '花在哪裡');
  await expect(spending.getByRole('link', { name: /E2E 買菜/ })).toContainText('多 1,000');
  await expect(spending.getByRole('link', { name: /E2E 書/ })).toContainText('上月沒有');

  await page.goto('/dashboard?month=2999-01');
  await expect(page).toHaveURL(/\/dashboard$/);
  await ready(page);
  await expect(page.getByRole('button', { name: '下個月' })).toBeDisabled();

  // 手機的箭頭和主數字的標題同一列，不另外占一列。
  await page.setViewportSize({ width: 390, height: 844 });
  await expect(page.getByRole('button', { name: '下個月' })).toBeDisabled();
  const middle = async (item: Locator) => { const box = (await item.boundingBox())!; return box.y + box.height / 2; };
  const arrow = await middle(page.getByRole('button', { name: '上個月' }));
  expect(Math.abs(arrow - await middle(page.getByRole('heading', { name: '本月結餘', level: 2 })))).toBeLessThan(4);
});

test('the reason for a failed load is told apart', async ({ authedPage: page }) => {
  let answer: number | 'offline' = 500;
  await page.route('**/api/home', route => answer === 'offline' ? route.abort() : route.fulfill({ status: answer, json: {} }));
  await page.goto('/dashboard');
  const alert = page.getByRole('main').getByRole('alert'), again = alert.getByRole('button', { name: '再試一次' });
  await expect(alert).toContainText('可能是伺服器暫時沒有回應');
  answer = 'offline';
  await again.click();
  await expect(alert).toContainText('連不上網路');
  answer = 403;
  await again.click();
  await expect(alert).toContainText('沒有權限');
  await expect(again).toBeVisible();
});

test('income categories open a month-filtered income list', async ({ authedPage: page, testUser }) => {
  const categoryId = await createE2EIncomeCategory(testUser.id, 'E2E 薪資分類');
  await createE2ETransaction(testUser.id, { type: 'income', amount: 5000, date: DAY, note: 'E2E 分類收入', categoryId });
  await page.goto(`/dashboard?month=${MONTH}`);
  const spending = block(page, '花在哪裡');
  await spending.getByRole('radiogroup').getByText('收入').click();
  await spending.getByRole('link', { name: /E2E 薪資分類/ }).click();
  await expect(page).toHaveURL((url) =>
    url.pathname === '/finance/transactions'
      && url.searchParams.get('type') === 'income'
      && url.searchParams.get('categoryId') === categoryId
      && url.searchParams.get('dateFrom') === `${MONTH}-01`
      && url.searchParams.get('dateTo') === `${MONTH}-28`
      && url.searchParams.get('includedInStats') === '1',
  );
  await expect(page.getByRole('row').filter({ hasText: 'E2E 分類收入' })).toBeVisible();
});

test.describe('touch homepage heatmap', () => {
  test.use({ hasTouch: true, viewport: { width: 390, height: 844 } });

  test('shows the amount of the tapped day before opening it', async ({ authedPage: page, testUser }) => {
    await createE2ETransaction(testUser.id, { date: DAY, amount: 4321, note: 'E2E 熱力圖觸控預覽' });
    await page.goto(`/dashboard?month=${MONTH}`);
    const heatmap = block(page, '每日消費');
    await expect(heatmap.getByText('點一天看金額，再點一次看明細')).toBeVisible();
    await heatmap.getByText('10', { exact: true }).tap();
    await expect(heatmap.getByText('2/10 週二').last()).toBeVisible();
    await expect(heatmap.getByText('4,321').last()).toBeVisible();
    await expect(page).toHaveURL(new RegExp(`/dashboard\\?month=${MONTH}`));

    const opened = async () => {
      await expect(page).toHaveURL(/\/finance\/transactions\?/);
      expect(Object.fromEntries(new URL(page.url()).searchParams)).toMatchObject({
        type: 'expense', dateFrom: DAY, dateTo: DAY, includedInStats: '1',
      });
    };
    await heatmap.getByRole('link', { name: '看這天' }).tap();
    await opened();

    // 再點一次同一天也會打開；沒有花錢的日子點幾次都留在首頁。
    await page.goBack();
    await expect(page).toHaveURL(new RegExp(`/dashboard\\?month=${MONTH}`));
    await heatmap.getByText('11', { exact: true }).tap();
    await heatmap.getByText('11', { exact: true }).tap();
    await expect(heatmap.getByText('2/11 週三').last()).toBeVisible();
    await heatmap.getByText('10', { exact: true }).tap();
    await expect(heatmap.getByRole('link', { name: '看這天' })).toBeVisible();
    await heatmap.getByText('10', { exact: true }).tap();
    await opened();
  });
});

test('one failed module does not affect the others', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { amount: 432, date: DAY });
  await callApi(page, 'POST', '/api/accounts', { name: 'E2E 存款', category: 'bank', currency: 'TWD', initialBalance: 5000 });
  let failing = true;
  await page.route('**/api/net-worth*', route => failing ? route.fulfill({ status: 500, json: {} }) : route.continue());
  await page.goto(`/dashboard?month=${MONTH}`);
  const worth = block(page, '總資產');
  await expect(worth.getByRole('alert')).toContainText('走勢暫時讀不到');
  await expect(worth.getByText('現金與銀行')).toBeVisible();
  await expect(block(page, '花在哪裡').getByText('432').first()).toBeVisible();
  failing = false;
  await worth.getByRole('button', { name: '再試一次' }).click();
  await expect(worth.getByRole('alert')).toHaveCount(0);
});

test('home keeps the last content while offline and says when it is from', async ({ authedPage: page, testUser, context }) => {
  await createE2ETransaction(testUser.id, { amount: 765, date: DAY });
  await page.goto(`/dashboard?month=${MONTH}`);
  await ready(page);
  await context.setOffline(true);
  await page.evaluate(() => window.dispatchEvent(new Event('assetpilot:data-changed')));
  await expect(page.getByRole('main').getByText(/連不上網路，這是 \d\d:\d\d 的內容/)).toBeVisible();
  await expect(block(page, '花在哪裡').getByText('765').first()).toBeVisible();
  await context.setOffline(false);
  await expect(page.getByText(/連不上網路，這是/)).toHaveCount(0);
});

test('隔很久才回來：以前記過的帳都算，不當成新的人', async ({ authedPage: page, testUser }) => {
  // 沒有指定帳戶，所以總資產還是 0；最近兩個月也沒有帳。
  await createE2ETransaction(testUser.id, { amount: 90, date: '2019-08-05', note: '好久以前的午餐' });
  await query('UPDATE transactions SET account_id = NULL WHERE user_id = $1', [testUser.id]);
  await page.goto('/dashboard');
  await ready(page);
  await expect(page.getByText('這個月還沒有紀錄').first()).toBeVisible();
  for (const text of ['先記一筆今天花的錢', '記下今天的午餐', '記下第一筆，就會看到這個月的狀況']) await expect(page.getByText(text)).toHaveCount(0);
  expect(await modules(page)).not.toEqual([]);
});

test('home refreshes after a transaction is recorded', async ({ authedPage: page, testUser }) => {
  await page.goto('/dashboard');
  // 教學展開時仍可直接記帳或匯入。
  await expect(page.getByText('先記一筆今天花的錢')).toBeVisible();
  await expect(page.getByRole('link', { name: '匯入以前的紀錄' })).toHaveAttribute('href', '/settings/export');
  expect(await modules(page)).toEqual([]);
  await page.getByRole('main').getByRole('button', { name: '記一筆' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.locator('#transaction-amount').fill('188');
  await pickAnyCategory(dialog);
  await saveButton(dialog).click();
  await expect(dialog).toBeHidden();
  await page.getByRole('navigation', { name: '主導覽列' }).getByRole('link', { name: '首頁' }).click();
  await expect(block(page, '最近交易').getByText('−188')).toBeVisible();
  await expect(page.getByText('先記一筆今天花的錢')).toHaveCount(0);

  // 停在首頁時，別的地方記了帳也會跟著更新。
  await createE2ETransaction(testUser.id, { amount: 277, note: 'E2E 另外記的' });
  await page.evaluate(() => window.dispatchEvent(new Event('assetpilot:data-changed')));
  await expect(block(page, '最近交易').getByText('E2E 另外記的')).toBeVisible();

  // 點一筆就打開那一筆的明細，不是整天的清單。
  await block(page, '最近交易').getByRole('link', { name: /E2E 另外記的/ }).click();
  await expect(page).toHaveURL(/\/finance\/transactions\?tx=/);
  await expect(page.getByRole('complementary', { name: '交易明細' }).getByText('E2E 另外記的')).toBeVisible();
});

test('phone navigation groups related pages and reports retain the dashboard month', async ({ authedPage: page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto('/dashboard?month=2026-02');
  const nav = page.getByRole('navigation', { name: '主導覽列' });
  await expect(nav.getByRole('link')).toHaveText(['首頁', '交易', '投資', '更多']);
  await expect(nav.getByRole('button', { name: '記一筆' })).toBeVisible();

  await block(page, '花在哪裡').getByRole('link', { name: '報表', exact: true }).click();
  await expect(page.getByLabel('從哪一天')).toHaveValue('2026-02-01');
  await expect(page.getByLabel('到哪一天')).toHaveValue('2026-02-28');
  await expect(nav.getByRole('link', { name: '更多' })).toHaveAttribute('aria-current', 'location');
  await nav.getByRole('link', { name: '更多' }).click();

  const main = page.getByRole('main');
  await expect(main.getByRole('link', { name: '固定收支' })).toBeVisible();
  await expect(main.getByRole('link', { name: '報表' })).toBeVisible();
  const invoice = main.getByRole('link', { name: '發票', exact: true });
  await expect(invoice).toBeVisible();
  await invoice.focus();
  await page.keyboard.press('Enter');
  await expect(page).toHaveURL(/\/finance\/invoices$/);
});

test('phone navigation replaces a frequent destination and keeps the choice after reload', async ({ authedPage: page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto('/more');
  const nav = page.getByRole('navigation', { name: '主導覽列' });
  const editor = page.getByRole('dialog', { name: '編輯底部導覽' });
  await page.getByRole('button', { name: '編輯底部導覽' }).click();
  await editor.getByRole('button', { name: '第 2 格：投資' }).click();
  await editor.getByRole('radio', { name: '行事曆' }).check();
  await editor.getByRole('button', { name: '儲存', exact: true }).click();
  await expect(nav.getByRole('link')).toHaveText(['首頁', '交易', '行事曆', '更多']);
  await page.reload();
  await expect(nav.getByRole('link')).toHaveText(['首頁', '交易', '行事曆', '更多']);

  // 選到另一格已經有的頁面時，兩格對調。
  await page.getByRole('button', { name: '編輯底部導覽' }).click();
  await editor.getByRole('radio', { name: '行事曆' }).check();
  await editor.getByRole('button', { name: '儲存', exact: true }).click();
  await expect(nav.getByRole('link')).toHaveText(['首頁', '行事曆', '交易', '更多']);

  await page.getByRole('button', { name: '編輯底部導覽' }).click();
  await editor.getByRole('button', { name: '恢復預設' }).click();
  await editor.getByRole('button', { name: '儲存', exact: true }).click();
  await expect(nav.getByRole('link')).toHaveText(['首頁', '交易', '投資', '更多']);
});

test('desktop sidebar always lists every section', async ({ authedPage: page }) => {
  await page.setViewportSize({ width: 1280, height: 900 });
  await page.goto('/stocks/dividends');
  const sidebar = page.getByRole('navigation', { name: '主導覽列' });
  await expect(sidebar.getByRole('link')).toHaveText(['首頁', '交易', '帳戶', '投資', '規劃', '分析', '設定']);
  await expect(sidebar.locator('[aria-current]')).toHaveText(['投資']);
});

test('home day and category drilldowns return through transaction details with month and filters intact', async ({ authedPage: page, testUser }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.addInitScript(({ userId }) => {
    const key = `assetpilot.primary-navigation.v1.${encodeURIComponent(userId)}`;
    window.localStorage.setItem(key, JSON.stringify(['home', 'stocks', 'accounts', 'reports']));
  }, { userId: testUser.id });
  const transactionDate = '2026-11-13';
  const categoryId = await createE2EExpenseCategory(testUser.id, 'E2E 熱力圖分類');
  await createE2ETransaction(testUser.id, {
    type: 'expense', amount: 830, date: transactionDate, note: 'E2E 逐層返回支出', categoryId,
  });

  await page.goto('/dashboard?month=2026-11');
  const heatmap = block(page, '每日消費');
  await heatmap.getByText('13', { exact: true }).click();
  const heatmapDate = heatmap.getByRole('link', { name: '看這天' });
  await heatmapDate.scrollIntoViewIfNeeded();
  const dashboardScroll = await page.evaluate(() => window.scrollY);
  await heatmapDate.click();

  await expect(page).toHaveURL((url) =>
    url.pathname === '/finance/transactions'
      && url.searchParams.get('type') === 'expense'
      && url.searchParams.get('dateFrom') === '2026-11-13'
      && url.searchParams.get('dateTo') === '2026-11-13'
      && url.searchParams.get('includedInStats') === '1',
  );
  await expect(page.getByRole('main').getByRole('link', { name: '更多', exact: true })).toHaveCount(0);
  const dateRow = page.getByRole('listitem').filter({ hasText: 'E2E 逐層返回支出' });
  await expect(dateRow).toBeVisible();
  await dateRow.getByRole('button').click();
  const detail = page.getByRole('dialog', { name: '交易明細' });
  await expect(detail.getByText('E2E 逐層返回支出')).toBeVisible();
  await expect(detail.locator('time[datetime="2026-11-13"]')).toBeVisible();
  await page.goBack();
  await expect(detail).toBeHidden();
  await expect(page).toHaveURL(/dateFrom=2026-11-13/);
  await page.goBack();
  await expect(page).toHaveURL('/dashboard?month=2026-11');
  await expect.poll(() => page.evaluate(() => window.scrollY)).toBeCloseTo(dashboardScroll, -2);
  await expect(page.getByRole('heading', { name: '首頁', level: 1 })).toBeAttached();
  await expect.poll(() => page.evaluate(() => window.scrollY)).toBeCloseTo(dashboardScroll, -2);

  await block(page, '花在哪裡')
    .getByRole('link', { name: /E2E 熱力圖分類/ })
    .click();
  await expect(page).toHaveURL((url) =>
    url.pathname === '/finance/transactions'
      && url.searchParams.get('categoryId') === categoryId
      && url.searchParams.get('type') === 'expense'
      && url.searchParams.get('dateFrom') === '2026-11-01'
      && url.searchParams.get('dateTo') === '2026-11-30'
      && url.searchParams.get('includedInStats') === '1',
  );
  const categoryRow = page.getByRole('listitem').filter({ hasText: 'E2E 逐層返回支出' });
  await expect(categoryRow).toBeVisible();
  await categoryRow.getByRole('button').click();
  const categoryDetail = page.getByRole('dialog', { name: '交易明細' });
  await expect(categoryDetail.getByText('E2E 逐層返回支出')).toBeVisible();
  await categoryDetail.getByRole('button', { name: '關閉', exact: true }).click();
  await expect(page).toHaveURL(/categoryId=/);
  await expect(categoryRow).toBeVisible();
  await page.goBack();
  await expect(page).toHaveURL('/dashboard?month=2026-11');
});

test('editing the home page applies at once, can be undone and follows the account', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { amount: 99, date: DAY });
  await page.goto(`/dashboard?month=${MONTH}`);
  await page.getByRole('button', { name: '編輯首頁' }).click();
  await expect(page.getByRole('heading', { name: '編輯首頁' })).toBeFocused();
  const heatmap = page.getByRole('switch', { name: '每日消費' });
  await heatmap.uncheck();
  await expect(page.getByText('首頁已更新')).toBeVisible();
  await page.getByRole('button', { name: '復原' }).click();
  await expect(heatmap).toBeChecked();
  await expect(page.getByText('已復原')).toBeVisible();

  // 只用鍵盤：關掉每日消費，把花在哪裡移到最近交易前面。焦點留在同一張卡片。
  await heatmap.focus();
  await page.keyboard.press('Space');
  await expect(heatmap).not.toBeChecked();
  const up = page.getByRole('button', { name: '上移花在哪裡' });
  await up.focus();
  await page.keyboard.press('Enter');
  await expect(up).toBeDisabled();
  await expect(page.locator('[data-home-edit="spending"] :focus')).toHaveCount(1);
  await page.getByRole('main').getByRole('button', { name: '完成' }).first().click();
  await expect(page.getByRole('button', { name: '編輯首頁' })).toBeFocused();
  await expect.poll(() => modules(page)).toEqual(['spending', 'recent', 'netWorth', 'upcoming']);

  await page.reload();
  await ready(page);
  await expect.poll(() => modules(page)).toEqual(['spending', 'recent', 'netWorth', 'upcoming']);

  await page.getByRole('button', { name: '編輯首頁' }).click();
  await page.getByRole('button', { name: '看資產' }).click();
  await expect(page.getByRole('button', { name: '看資產' })).toHaveAttribute('aria-pressed', 'true');
  await expect(page.getByRole('switch', { name: '投資' })).toBeChecked();
  await expect(page.getByRole('switch', { name: '花在哪裡' })).not.toBeChecked();
  await page.getByRole('button', { name: '恢復預設' }).click();
  await expect(page.getByRole('button', { name: '每天記帳' })).toHaveAttribute('aria-pressed', 'true');
  await expect(heatmap).toBeChecked();
});

test('modules can be reordered by dragging, and a failed save goes back', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { amount: 99, date: DAY });
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto(`/dashboard?month=${MONTH}`);
  await page.getByRole('button', { name: '編輯首頁' }).click();
  const cards = () => page.locator('[data-home-edit]').evaluateAll(nodes => nodes.map(node => node.getAttribute('data-home-edit')));
  const drag = async (id: string, to: string) => {
    const grip = page.locator(`[data-home-edit="${id}"] [title="拖曳排序"]`), target = page.locator(`[data-home-edit="${to}"]`);
    await page.locator('[data-home-edit]').first().evaluate(node => window.scrollTo(0, node.getBoundingClientRect().top + window.scrollY - 160));
    await settled(page);
    const from = (await grip.boundingBox())!, end = (await target.boundingBox())!;
    await page.mouse.move(from.x + 10, from.y + 10);
    await page.mouse.down();
    await page.mouse.move(from.x + 10, end.y + end.height * 0.3, { steps: 8 });
    await page.mouse.up();
  };
  const saved = page.waitForResponse(response => response.url().endsWith('/api/user/settings/home') && response.request().method() === 'PUT');
  await drag('spending', 'recent');
  expect((await saved).ok()).toBeTruthy();
  expect((await cards()).slice(0, 2)).toEqual(['spending', 'recent']);

  await page.route('**/api/user/settings/home', route => route.fulfill({ status: 500, json: {} }));
  await drag('recent', 'spending');
  await expect(page.getByText('沒有存好，首頁維持原樣。請再試一次。')).toBeVisible();
  await expect.poll(async () => (await cards()).slice(0, 2)).toEqual(['spending', 'recent']);
});

test('a viewer sees no way to record but can arrange the home page', async ({ authedPage: page, testUser }) => {
  const ledger = await createSharedLedger(page, 'E2E 檢視首頁');
  try {
    await createE2ETransaction(ledger.dataOwner, { amount: 246, date: DAY });
    await query("UPDATE ledger_members SET role = 'viewer' WHERE ledger_id = $1 AND user_id = $2", [ledger.id, testUser.id]);
    await page.addInitScript(id => window.localStorage.setItem('assetpilot.active-ledger-id', id), ledger.id);
    await page.goto(`/dashboard?month=${MONTH}`);
    await expect(block(page, '花在哪裡').getByText('246').first()).toBeVisible();
    await page.getByRole('button', { name: '編輯首頁' }).click();
    await page.getByRole('button', { name: '簡單' }).click();
    await expect(page.getByText('首頁已更新')).toBeVisible();
    await page.getByRole('main').getByRole('button', { name: '完成' }).first().click();
    await expect.poll(() => modules(page)).toEqual(['recent', 'upcoming']);
  } finally {
    await query('DELETE FROM transactions WHERE user_id = $1', [ledger.dataOwner]);
    await query('DELETE FROM financial_ledgers WHERE id = $1', [ledger.id]);
  }
});

test('tool search finds invoices by their aliases', async ({ authedPage: page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto('/more');
  await page.getByRole('main').getByRole('button', { name: '搜尋功能或交易' }).click();
  const panel = page.getByRole('dialog', { name: '搜尋' });
  const search = panel.getByRole('combobox');
  await search.fill('固定');
  await expect(panel.getByRole('option', { name: '固定收支' })).toBeVisible();
  await expect(panel.getByRole('option', { name: '報表' })).toHaveCount(0);
  for (const term of ['發票', '電子發票', '發票存摺', '載具']) {
    await search.fill(term);
    await expect(panel.getByRole('option').first()).toHaveAccessibleName(/^發票/);
    await expect(panel.getByRole('option', { name: '固定收支' })).toHaveCount(0);
  }
  await search.fill('zzzz');
  await expect(panel.getByRole('status')).toHaveText('沒有叫「zzzz」的功能');
  await panel.getByRole('button', { name: '取消' }).click();
  await expect(panel).toBeHidden();
  await expect(page.getByRole('button', { name: '版本資訊' })).toBeVisible();
});

test('more directory reflows with viewport size and larger text', async ({ authedPage: page }) => {
  await page.goto('/more');
  const grid = page.locator('.more-grid').first();
  const columns = () => grid.evaluate((element) => getComputedStyle(element).gridTemplateColumns.split(' ').length);
  for (const [width, count] of [[1280, 3], [390, 2], [280, 1]]) {
    await page.setViewportSize({ width, height: 844 });
    await expect.poll(columns).toBe(count);
  }
  await page.setViewportSize({ width: 390, height: 844 });
  await page.locator('html').evaluate((element) => { element.style.fontSize = '28px'; });
  await expect.poll(columns).toBe(1);
});
