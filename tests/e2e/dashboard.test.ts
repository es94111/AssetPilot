// tests/e2e/dashboard.test.ts — 儀表板（issue #264）
// 以 tests/e2e/support/fixtures.ts 的 authedPage 注入可重現的已登入測試使用者，
// 不依賴任何正式環境登入憑證（取代先前「暫時假定已登入狀態」的佔位測試）。
import { test, expect } from './support/fixtures';
import { createE2ETransaction } from './support/testUser';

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
