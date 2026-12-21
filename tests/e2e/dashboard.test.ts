// tests/e2e/dashboard.test.ts — 儀表板（issue #264）
// 以 tests/e2e/support/fixtures.ts 的 authedPage 注入可重現的已登入測試使用者，
// 不依賴任何正式環境登入憑證（取代先前「暫時假定已登入狀態」的佔位測試）。
import { test, expect } from './support/fixtures';
import { createE2EExpenseCategory, createE2EIncomeCategory, createE2ETransaction } from './support/testUser';

test('dashboard loads and shows income/expense totals for seeded data', async ({ authedPage, testUser }) => {
  // 固定交易與查詢的月份，避免 CI 與帳本時區在跨月時取到不同資料。
  const month = '2026-02';
  const date = `${month}-10`;
  await createE2ETransaction(testUser.id, { type: 'income', amount: 50000, date, note: 'E2E 薪資' });
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 1200, date, note: 'E2E 午餐' });
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 600, date, note: '排除項', excludeFromStats: true });
  await createE2ETransaction(testUser.id, { type: 'transfer_in', amount: 900, date, note: '帳戶間轉入' });
  await createE2ETransaction(testUser.id, { type: 'transfer_out', amount: 900, date, note: '帳戶間轉出' });
  const stats = await authedPage.request.get('/api/transactions?includedInStats=1');
  expect(stats.ok()).toBeTruthy();
  expect((await stats.json()).data.map((tx: { note: string }) => tx.note).sort()).toEqual(['E2E 午餐', 'E2E 薪資']);

  await authedPage.goto(`/dashboard?month=${month}`);

  await expect(authedPage.getByRole('heading', { name: '儀表板', level: 1 })).toBeVisible();
  // Hero 區塊顯示本月淨額（50,000 - 1,200 = 48,800）及收入／支出金額連結。
  await expect(authedPage.getByRole('heading', { name: 'NT$ 48,800', level: 2 })).toBeVisible();
  await expect(authedPage.getByRole('link', { name: '收入 NT$ 50,000' })).toBeVisible();
  await authedPage.getByRole('link', { name: '支出 NT$ 1,200' }).click();
  await expect(authedPage.getByRole('row').filter({ hasText: 'E2E 午餐' })).toBeVisible();
  await expect(authedPage.getByRole('row').filter({ hasText: '排除項' })).toHaveCount(0);
  const openFilters = authedPage.locator('button[aria-controls="transaction-filters"]');
  await openFilters.click();
  const onlyStats = authedPage.getByRole('checkbox', { name: '僅顯示計入統計的交易' });
  const type = authedPage.locator('#transaction-filter-type');
  await expect(type.locator('option[value="transfer"]')).toBeDisabled();
  await onlyStats.uncheck();
  await authedPage.getByRole('button', { name: '套用', exact: true }).click();
  await expect(authedPage.getByRole('row').filter({ hasText: '排除項' })).toBeVisible();
  await openFilters.click();
  await type.selectOption('transfer');
  await onlyStats.check();
  await expect(type).toHaveValue('');
});

test('dashboard defaults to the core modules', async ({ authedPage: page }) => {
  await page.goto('/dashboard?month=2026-02');

  const modules = page.locator('[data-dashboard-module]');
  await expect(modules).toHaveCount(5);
  for (const [index, id] of ['summary', 'heatmap', 'spending', 'recent', 'assets'].entries()) {
    await expect(modules.nth(index)).toHaveAttribute('data-dashboard-module', id);
    await expect(page.locator(`[data-dashboard-module="${id}"]`)).toBeVisible();
  }
});

test('dashboard income category amounts open a month-filtered income list', async ({ authedPage: page, testUser }) => {
  const month = '2026-02';
  const categoryId = await createE2EIncomeCategory(testUser.id, 'E2E 薪資分類');
  await createE2ETransaction(testUser.id, {
    type: 'income', amount: 5000, date: `${month}-10`, note: 'E2E 分類收入', categoryId,
  });

  // Income categories are hidden on the first-run layout; show them the same
  // way the personalization dialog does (account-scoped device preference).
  const current = await page.request.get('/api/user/settings/dashboard');
  expect(current.ok()).toBeTruthy();
  const { layout, updatedAt } = await current.json();
  const saved = await page.request.put('/api/user/settings/dashboard', {
    headers: { Origin: new URL(current.url()).origin },
    data: {
      layout: { ...layout, hiddenModules: layout.hiddenModules.filter((id: string) => id !== 'incomeRecent') },
      expectedUpdatedAt: updatedAt,
    },
  });
  expect(saved.ok(), await saved.text()).toBeTruthy();

  await page.goto(`/dashboard?month=${month}`);
  await expect(page.locator('[data-dashboard-module="incomeRecent"]')).toBeVisible();
  const category = page.getByRole('link', { name: /E2E 薪資分類/ });
  await expect(category).toBeVisible();
  await category.click();

  await expect(page).toHaveURL((url) =>
    url.pathname === '/finance/transactions'
      && url.searchParams.get('type') === 'income'
      && url.searchParams.get('categoryId') === categoryId
      && url.searchParams.get('dateFrom') === `${month}-01`
      && url.searchParams.get('dateTo') === `${month}-28`
      && url.searchParams.get('includedInStats') === '1',
  );
  await expect(page.getByRole('row').filter({ hasText: 'E2E 分類收入' })).toBeVisible();
});

test.describe('touch homepage heatmap', () => {
  test.use({ hasTouch: true, viewport: { width: 390, height: 844 } });

  test('previews the amount before opening the tapped day', async ({ authedPage: page, testUser }) => {
    const month = '2026-02';
    const date = `${month}-10`;
    await createE2ETransaction(testUser.id, { date, amount: 4321, note: 'E2E 熱力圖觸控預覽' });
    await page.goto(`/dashboard?month=${month}`);

    const heatmap = page.getByRole('region', { name: '每日消費' });
    const day = heatmap.locator(`[data-date="${date}"]`);
    await expect(heatmap.getByText('NT$ 4,321')).toBeVisible();
    await day.tap();
    await expect(heatmap.getByRole('status')).toContainText('NT$ 4,321');
    await expect(page).toHaveURL(new RegExp(`/dashboard\\?month=${month}`));

    await day.tap();
    await expect(page).toHaveURL(/\/finance\/transactions\?/);
    expect(Object.fromEntries(new URL(page.url()).searchParams)).toMatchObject({
      type: 'expense', dateFrom: date, dateTo: date, includedInStats: '1',
    });
  });
});

test('phone navigation groups related pages and reports retain the dashboard month', async ({ authedPage: page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto('/dashboard?month=2026-02');
  const nav = page.getByRole('navigation');
  await expect(nav.getByRole('link')).toHaveText(['首頁', '記帳', '股票', '更多']);
  await expect(page.getByRole('link', { name: '記一筆', exact: true })).toHaveCount(1);

  await page.getByRole('link', { name: '查看報表', exact: true }).click();
  await expect(page.getByLabel('開始')).toHaveValue('2026-02-01');
  await expect(page.getByLabel('結束')).toHaveValue('2026-02-28');
  await expect(nav.getByRole('link', { name: '更多' })).toHaveAttribute('aria-current', 'location');
  await nav.getByRole('link', { name: '更多' }).click();

  await expect(page.getByRole('link', { name: '固定收支' })).toBeVisible();
  await expect(page.getByRole('link', { name: '統計報表' })).toBeVisible();
  const invoice = page.getByRole('link', { name: '發票', exact: true });
  await expect(invoice).toBeVisible();
  await invoice.focus();
  await page.keyboard.press('Enter');
  await expect(page).toHaveURL(/\/finance\/invoices$/);
});

test('phone navigation replaces a frequent destination and keeps the choice after reload', async ({ authedPage: page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto('/more');
  await page.getByRole('button', { name: '編輯常用導覽' }).click();
  const editor = page.getByRole('dialog', { name: '編輯常用導覽' });
  await expect(editor.getByRole('checkbox', { name: /加入.*行事曆/ })).toBeVisible();
  await expect(editor.getByRole('checkbox', { name: /加入.*目標/ })).toBeVisible();
  await editor.getByRole('checkbox', { name: /加入.*行事曆/ }).click();
  await editor.getByRole('button', { name: '套用', exact: true }).click();

  const nav = page.getByRole('navigation', { name: '主導覽列' });
  await expect(nav.getByRole('link')).toHaveText(['首頁', '記帳', '股票', '行事曆', '更多']);
  await page.reload();
  await expect(page.getByRole('navigation', { name: '主導覽列' }).getByRole('link'))
    .toHaveText(['首頁', '記帳', '股票', '行事曆', '更多']);
});

test('desktop sidebar can replace and restore a frequent destination', async ({ authedPage: page }) => {
  await page.setViewportSize({ width: 1280, height: 900 });
  await page.goto('/dashboard');
  const sidebar = page.getByRole('navigation', { name: '主導覽列' });
  await expect(sidebar.getByRole('link')).toHaveText(['首頁', '記帳', '股票', '更多']);
  await page.getByRole('button', { name: '編輯常用導覽' }).first().click();
  const editor = page.getByRole('dialog', { name: '編輯常用導覽' });
  await editor.getByRole('checkbox', { name: /加入.*統計報表/ }).click();
  await editor.getByRole('button', { name: '套用', exact: true }).click();
  await expect(sidebar.getByRole('link')).toHaveText(['首頁', '記帳', '股票', '統計報表', '更多']);

  await page.getByRole('button', { name: '編輯常用導覽' }).first().click();
  const resetEditor = page.getByRole('dialog', { name: '編輯常用導覽' });
  await resetEditor.getByRole('button', { name: '重設', exact: true }).click();
  await resetEditor.getByRole('button', { name: '套用', exact: true }).click();
  await expect(sidebar.getByRole('link')).toHaveText(['首頁', '記帳', '股票', '更多']);
});

test('dashboard date and category drilldowns return through transaction details with month and filters intact', async ({ authedPage: page, testUser }) => {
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
  const heatmapDate = page.getByRole('region', { name: '每日消費' })
    .getByRole('link', { name: `13 (${transactionDate})：NT$ 830，查看全部交易`, exact: true });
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
  await dateRow.getByRole('button', { name: '查看交易明細' }).click();
  const detail = page.getByRole('dialog', { name: '交易明細' });
  await expect(detail.getByText('E2E 逐層返回支出')).toBeVisible();
  await expect(detail.getByText('2026-11-13')).toBeVisible();
  await page.goBack();
  await expect(detail).toBeHidden();
  await expect(page).toHaveURL(/dateFrom=2026-11-13/);
  await page.goBack();
  await expect(page).toHaveURL('/dashboard?month=2026-11');
  await expect.poll(() => page.evaluate(() => window.scrollY)).toBeCloseTo(dashboardScroll, -2);
  await expect(page.getByRole('heading', { name: '儀表板', level: 1 })).toBeVisible();
  await expect.poll(() => page.evaluate(() => window.scrollY)).toBeCloseTo(dashboardScroll, -2);

  await page.getByRole('region', { name: '支出分類' })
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
  await categoryRow.getByRole('button', { name: '查看交易明細' }).click();
  const categoryDetail = page.getByRole('dialog', { name: '交易明細' });
  await expect(categoryDetail.getByText('E2E 逐層返回支出')).toBeVisible();
  await categoryDetail.getByRole('button', { name: '關閉交易明細' }).click();
  await expect(page).toHaveURL(/categoryId=/);
  await expect(categoryRow).toBeVisible();
  await page.goBack();
  await expect(page).toHaveURL('/dashboard?month=2026-11');
});

test('dashboard personalization saves order and visibility locally across a fresh page load', async ({ authedPage: page }) => {
  await page.goto('/dashboard?month=2026-11');
  await page.getByRole('button', { name: '編輯首頁' }).click();
  const editor = page.getByRole('dialog', { name: '自訂首頁' });
  const heatmapToggle = editor.getByRole('checkbox', { name: '每日消費' });
  await heatmapToggle.uncheck();
  await editor.getByRole('button', { name: /支出分類.*上移/ }).click();
  await editor.getByRole('button', { name: /支出分類.*上移/ }).click();
  await editor.getByRole('button', { name: '套用', exact: true }).click();
  await expect(editor).toBeHidden();
  await expect(page.getByRole('region', { name: '每日消費' })).toHaveCount(0);

  await page.reload();
  await expect(page.getByRole('region', { name: '每日消費' })).toHaveCount(0);
  const categories = page.getByRole('region', { name: '支出分類' });
  const summary = page.getByRole('region', { name: '每月收支總覽' });
  await expect(categories).toBeVisible();
  await expect(summary).toBeVisible();
  const moduleOrder = await page.locator('[data-dashboard-module]').evaluateAll((nodes) =>
    nodes.map((node) => node.getAttribute('data-dashboard-module')),
  );
  expect(moduleOrder.indexOf('spending')).toBeLessThan(moduleOrder.indexOf('summary'));

  await page.getByRole('button', { name: '編輯首頁' }).click();
  const resetEditor = page.getByRole('dialog', { name: '自訂首頁' });
  await resetEditor.getByRole('button', { name: '重設' }).click();
  await resetEditor.getByRole('button', { name: '套用', exact: true }).click();
  await expect(page.getByRole('region', { name: '每日消費' })).toBeVisible();
});

test('tool search finds invoices by their aliases and restores visible destinations', async ({ authedPage: page }) => {
  await page.goto('/more');
  const search = page.getByRole('searchbox', { name: '搜尋功能' });
  await search.fill('固定');
  await expect(page.getByRole('link', { name: '固定收支' })).toBeVisible();
  await expect(page.getByRole('link', { name: '統計報表' })).toHaveCount(0);
  for (const term of ['發票', '電子發票', '發票存摺']) {
    await search.fill(term);
    await expect(page.getByRole('link', { name: '發票', exact: true })).toBeVisible();
    await expect(page.getByRole('link', { name: '固定收支' })).toHaveCount(0);
  }
  await search.fill('zzzz');
  await expect(page.getByRole('status').filter({ hasText: '找不到符合的功能' })).toBeVisible();
  await search.fill('');
  await expect(page.getByRole('link', { name: '固定收支' })).toBeVisible();
  await expect(page.getByRole('button', { name: '版本資訊' })).toBeVisible();
});

test('more directory reflows with viewport size and larger text', async ({ authedPage: page }) => {
  await page.goto('/more');
  const grid = page.locator('.more-directory-grid').first();
  const columns = () => grid.evaluate((element) => getComputedStyle(element).gridTemplateColumns.split(' ').length);
  for (const [width, count] of [[1280, 3], [390, 2], [320, 1]]) {
    await page.setViewportSize({ width, height: 844 });
    await expect.poll(columns).toBe(count);
  }
  await page.setViewportSize({ width: 390, height: 844 });
  await page.locator('html').evaluate((element) => { element.style.fontSize = '28px'; });
  await expect.poll(columns).toBe(1);
  await page.setViewportSize({ width: 1280, height: 844 });
  await expect.poll(columns).toBe(1);
});
