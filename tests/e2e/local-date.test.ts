// tests/e2e/local-date.test.ts — 「今天」與「這個月」以帳本的時區為準
// 台灣早上 8 點以前，世界標準時間還是前一天。瀏覽器設成別的時區，確認用的不是瀏覽器或世界標準時間。
import { test, expect } from './support/fixtures';
import { createE2EStock, createE2ETransaction } from './support/testUser';

test.use({ timezoneId: 'America/Los_Angeles' });

const NOW = new Date('2026-12-31T23:30:00Z'); // 臺北 2027-01-01 07:30
const TODAY = '2027-01-01';

test('早上 8 點以前，每個新增表單預設今天，不是昨天', async ({ authedPage: page, baseURL, testUser }) => {
  await createE2EStock(testUser.id);
  for (const account of [{ name: '薪轉戶', category: 'bank' }, { name: '信用卡', category: 'credit_card', initialBalance: -500 }]) {
    const created = await page.request.post('/api/accounts', { headers: { Origin: new URL(baseURL!).origin }, data: { currency: 'TWD', initialBalance: 0, ...account } });
    expect(created.ok(), await created.text()).toBeTruthy();
  }
  await page.clock.setFixedTime(NOW);
  const dialog = page.getByRole('dialog');

  await page.goto('/finance/transactions?action=add');
  await expect(dialog.locator('#transaction-date')).toHaveValue(TODAY);

  await page.goto('/finance/accounts');
  await page.getByRole('button', { name: '信用卡還款' }).click();
  await expect(dialog.getByLabel('還款日期')).toHaveValue(TODAY);

  await page.goto('/finance/recurring');
  await page.getByRole('button', { name: '新增固定收支' }).click();
  await expect(dialog.getByLabel('起始日期')).toHaveValue(TODAY);

  await page.goto('/stocks/transactions');
  await page.getByRole('main').getByRole('button', { name: '記買進' }).click();
  await expect(dialog.getByLabel('日期')).toHaveValue(TODAY);

  await page.goto('/stocks/dividends');
  await page.getByRole('main').getByRole('button', { name: '記股利' }).first().click();
  await expect(dialog.getByLabel('日期', { exact: true })).toHaveValue(TODAY);

  await page.goto('/stocks/settings');
  await page.getByRole('main').getByRole('button', { name: '新增定期定額' }).first().click();
  await expect(dialog.getByLabel('從哪天開始')).toHaveValue(TODAY);
});

test('早上 8 點以前，今天的交易不標成未來，預算頁開在這個月', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 60, date: TODAY, note: '今天的早餐' });
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 90, date: '2027-01-02', note: '明天的早餐' });
  await page.clock.setFixedTime(NOW);

  await page.goto('/finance/transactions');
  await expect(page.getByRole('row').filter({ hasText: '明天的早餐' })).toContainText('未來交易');
  await expect(page.getByRole('row').filter({ hasText: '今天的早餐' })).not.toContainText('未來交易');

  await page.goto('/finance/budget');
  await expect(page.getByText('2027 年 1 月')).toBeVisible();
});
