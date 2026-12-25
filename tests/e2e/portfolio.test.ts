// tests/e2e/portfolio.test.ts — 持股（issue #264）
//
// 股票透過 fixtures 直接寫入 DB（避免呼叫 TWSE／Yahoo Finance 等外部報價
// API，確保測試可重現且不受外部服務可用性影響）。測試聚焦在「記一筆買進
// 交易後，持股總覽會正確反映」這段使用者可觀察到的行為。
import { test, expect } from './support/fixtures';
import { createE2EStock } from './support/testUser';

test('recording a buy transaction surfaces the holding in the portfolio', async ({ authedPage, testUser }) => {
  await createE2EStock(testUser.id, { symbol: '2330', name: '台積電', market: 'TW' });

  await authedPage.goto('/stocks/transactions');
  await expect(authedPage.getByRole('heading', { name: '投資', level: 1 }).first()).toBeVisible();

  // 帳本是空的，用空白畫面的按鈕。股票要自己選，不會猜。
  await authedPage.getByRole('button', { name: '記第一筆買進' }).click();
  const dialog = authedPage.getByRole('dialog', { name: '記買進' });
  await dialog.getByLabel('股票', { exact: true }).selectOption({ label: '台積電 2330' });
  await dialog.getByLabel('股數').fill('1000');
  await dialog.getByLabel('每股價格').fill('600');
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog).toHaveCount(0); // 沒有任何錯誤才會關閉

  const row = authedPage.locator('[data-trade]');
  await expect(row).toContainText('台積電');
  await expect(row).toContainText('買進 1,000 股');
  await expect(row).toContainText('600');

  await authedPage.goto('/stocks/portfolio');
  await expect(authedPage.getByRole('heading', { name: '投資', level: 1 }).first()).toBeVisible();
  const held = authedPage.locator('[data-stock="2330"]');
  await expect(held).toContainText('台積電');
  await expect(held).toContainText('1,000 股');
});

test('股票設定的台股現價保留小數', async ({ authedPage: page }) => {
  const stockSettings = { portfolioSummary: { totalMarketValue: 0, totalCost: 0, totalDividendTwd: 0 }, stocks: [{ id: 's', symbol: '2884', name: '玉山金', market: 'TW', currency: 'TWD', currentPrice: 22.85, delisted: false }] };
  await page.route('**/api/stocks?*', (route) => route.fulfill({ json: stockSettings }));
  await page.route('**/api/stocks', (route) => route.fulfill({ json: stockSettings }));
  await page.goto('/stocks/portfolio');
  const row = page.locator('[data-status="2884"]');
  await expect(row).toBeVisible();
  await expect(row).toContainText('玉山金');
  await expect(row).toContainText('22.85');
});
