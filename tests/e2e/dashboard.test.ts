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

  await authedPage.goto(`/dashboard?month=${month}`);

  await expect(authedPage.getByRole('heading', { name: '儀表板', level: 1 })).toBeVisible();
  // Hero 區塊顯示本月淨額（50,000 - 1,200 = 48,800）及收入／支出金額連結。
  await expect(authedPage.getByRole('heading', { name: 'NT$ 48,800', level: 2 })).toBeVisible();
  await expect(authedPage.getByRole('link', { name: '收入 NT$ 50,000' })).toBeVisible();
  await expect(authedPage.getByRole('link', { name: '支出 NT$ 1,200' })).toBeVisible();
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

  await expect(page.getByRole('link', { name: '固定收支' })).toBeHidden();
  await page.getByText('帳務管理', { exact: true }).click();
  await expect(page.getByRole('link', { name: '固定收支' })).toBeVisible();
  await page.getByText('預算與報表', { exact: true }).click();
  await expect(page.getByRole('link', { name: '固定收支' })).toBeHidden();
  await expect(page.getByRole('link', { name: '統計報表' })).toBeVisible();
});
