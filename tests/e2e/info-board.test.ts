// tests/e2e/info-board.test.ts — 年度月表：合計、父子分類、現金股利的說明
import { query } from './support/db';
import { test, expect } from './support/fixtures';
import { createE2EExpenseCategory, createE2EIncomeCategory, createE2EStock, createE2ETransaction } from './support/testUser';

/** 臺北的今天，和伺服器相同。 */
const today = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Taipei' }).format(new Date());

test('結餘與儲蓄率由收入和支出算出來，父分類可以展開', async ({ authedPage: page, testUser }) => {
  const date = today();
  const salary = await createE2EIncomeCategory(testUser.id, '測試薪資'), food = await createE2EExpenseCategory(testUser.id, '測試餐飲');
  const lunch = await createE2EExpenseCategory(testUser.id, '測試午餐', food), dinner = await createE2EExpenseCategory(testUser.id, '測試晚餐', food);
  await createE2ETransaction(testUser.id, { type: 'income', date, amount: 5000, categoryId: salary });
  await createE2ETransaction(testUser.id, { date, amount: 700, categoryId: lunch });
  await createE2ETransaction(testUser.id, { date, amount: 300, categoryId: dinner });
  await page.goto('/finance/info-board');
  await expect(page.getByTestId('board-net')).toHaveText('NT$4,000');
  await expect(page.getByText('存下收入的 80%')).toBeVisible();
  const table = page.getByRole('table', { name: /每月收支$/ });
  await expect(table.getByRole('row', { name: /^結餘/ })).toContainText('4,000');
  await expect(table.getByRole('row', { name: /^儲蓄率/ })).toContainText('80%');
  await expect(table.getByRole('row', { name: /^測試午餐/ })).toHaveCount(0);
  await table.getByRole('button', { name: '測試餐飲' }).click();
  await expect(table.getByRole('row', { name: /^測試午餐/ })).toContainText('700');
  await expect(page.getByText(/不含股利/)).toHaveCount(0);
});

test('月底收盤價還沒查到時標示不完整，查好會自己更新', async ({ authedPage: page }) => {
  let reads = 0;
  const board = (pending: boolean) => ({
    year: 2026, visibleThroughMonthIndex: 4, hasRecordedData: true, pricesPending: pending, incompleteMonths: pending ? [0, 1, 2] : [1],
    sections: [{ title: '資產市值', totalLabel: '資產總計', totalMode: 'change', tone: 'asset', rows: [{ group: '投資', item: '2330 台積電', values: [pending ? 900 : 700, 900, 900, 900, 900, 0, 0, 0, 0, 0, 0, 0] }] }],
  });
  await page.route('**/api/reports?include=infoBoard', async (route) => {
    const response = await route.fetch();
    await route.fulfill({ json: { ...await response.json(), infoBoard: board(++reads === 1) } });
  });
  await page.goto('/finance/info-board');
  await expect(page.getByText('＊正在查月底的收盤價，1～3 月先用現在的股價算，查好會自動更新。')).toBeVisible();
  const table = page.getByRole('table', { name: /資產與負債/ });
  await expect(table.getByRole('columnheader', { name: '1月＊' })).toBeVisible();
  await expect(page.getByText('＊2 月有股票沒有月底的收盤價，用現在的股價算。')).toBeVisible({ timeout: 10_000 });
  await expect(table.getByRole('columnheader', { name: '1月', exact: true })).toBeVisible();
  await expect(table.getByRole('row', { name: /^投資/ })).toContainText('700');
  expect(reads).toBe(2);
});

test('收入含現金股利時寫清楚，報表的收入不含它', async ({ authedPage: page, testUser }) => {
  const date = today(), stock = await createE2EStock(testUser.id, { market: 'US' }); // 台股會去補抓月底收盤價，測試不連外網
  await createE2ETransaction(testUser.id, { type: 'income', date, amount: 5000 });
  await query(`INSERT INTO stock_dividends (id, user_id, stock_id, amount, shares, date, created_at, reinvest, cash_dividend, stock_dividend_shares, account_id, note)
    VALUES ($1, $2, $3, 100, 0, $4, 1, 0, 100, 0, '', '')`, [`${testUser.id}-d`, testUser.id, stock.id, date]);
  await page.goto('/finance/info-board');
  await expect(page.getByText('收入（含現金股利）')).toBeVisible();
  await expect(page.getByText('報表和首頁的收入只算記帳的，不含股利', { exact: false })).toBeVisible();
  const table = page.getByRole('table', { name: /每月收支$/ });
  await expect(table.getByRole('row', { name: /^收入/ })).toContainText('8,150'); // 100 美元，內建匯率 31.5
  await expect(table.getByRole('row', { name: /^現金股利/ })).toContainText('3,150');
  await page.goto('/finance/reports?type=income');
  await expect(page.getByTestId('report-total')).toHaveText('NT$5,000');
});
