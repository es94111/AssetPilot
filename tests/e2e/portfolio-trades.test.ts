// tests/e2e/portfolio-trades.test.ts — 投資的交易分頁：篩選、換頁、明細、批次刪除
import type { Page } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { callApi } from './support/api';
import { test, expect } from './support/fixtures';
import { SUNDAY, holding, portfolioOf } from './support/portfolio';
import { createE2EStock } from './support/testUser';

test.use({ viewport: { width: 1440, height: 900 }, timezoneId: 'America/New_York' });
test.beforeEach(async ({ authedPage: page }) => { await page.clock.setFixedTime(SUNDAY); });

const rows = (page: Page) => page.locator('[data-trade]');
/** 按「全部、買進、賣出」。輸入框藏在標籤裡，按的是標籤。 */
const kind = (page: Page, name: string) => page.getByRole('radiogroup', { name: '買進或賣出' }).getByText(name, { exact: true }).click();
const more = async (page: Page, name: RegExp) => { await page.getByRole('main').getByRole('button', { name: '更多動作' }).click(); await page.getByRole('menuitem', { name }).click(); };
const trade = (i: number, fields: object = {}) => ({
  id: `t${i}`, stock_id: 'fake-2330', type: 'buy', date: '2026-12-01', shares: 10, price: 600.5, fee: 20, tax: 0, day_trade: 0, account_id: null, note: '', created_at: i,
  symbol: '2330', stock_name: '台積電', market: 'TW', currency: 'TWD', ...fields,
});
/** 用假的買賣打開。 */
async function open(page: Page, trades: object[], path = '/stocks/transactions') {
  await page.route((url) => url.pathname === '/api/stocks', (route) => route.fulfill({ json: portfolioOf([holding('2330', '台積電'), holding('AAPL', 'Apple', { market: 'US', currency: 'USD', fxRateToTwd: 32 })]) }));
  await page.route((url) => url.pathname === '/api/stock-transactions', (route) => route.fulfill({ json: trades }));
  await page.goto(path);
}

test('依月份分組，買賣、個股、搜尋、日期都能篩，條件留在網址', async ({ authedPage: page }, testInfo) => {
  const apple = { stock_id: 'fake-AAPL', symbol: 'AAPL', stock_name: 'Apple', market: 'US', currency: 'USD', price: 271.3, shares: 1.5, fee: 0 };
  await open(page, [trade(1), trade(2, { type: 'sell', tax: 18, day_trade: 1 }), trade(3, { ...apple, date: '2026-11-03' }), trade(4, { date: '2025-12-30' })]);
  await expect(page.getByRole('heading', { level: 2 })).toHaveText(['12月', '11月', '2025 年 12 月']);
  await expect(rows(page).nth(1)).toContainText('賣出 10 股・當沖');
  await expect(rows(page).nth(2)).toContainText('US$406.95');
  // 台股價格有小數，合計是整數，不同幣別分開加。
  await expect(rows(page).first()).toContainText('600.50');
  await expect(page.getByTestId('trade-sums')).toContainText('US$406.95');
  await expect(page.getByTestId('trade-sums')).toContainText('一共 4 筆');
  await assertNoSeriousA11yViolations(page, testInfo, 'stock-trades');

  await kind(page, '賣出');
  await expect(rows(page)).toHaveCount(1);
  await expect(page).toHaveURL(/type=sell/);
  await kind(page, '全部');
  await page.getByRole('searchbox').fill('aapl');
  await expect(rows(page)).toHaveCount(1);
  await expect(page).toHaveURL(/q=aapl/);
  await page.reload();
  await expect(rows(page)).toHaveCount(1);
  await page.getByRole('searchbox').fill('沒有這檔');
  await page.getByRole('button', { name: '清除篩選' }).click();
  await expect(rows(page)).toHaveCount(4);

  await page.getByRole('main').getByRole('button', { name: '日期', exact: true }).click();
  await page.getByRole('button', { name: '2025 年', exact: true }).click();
  await expect(rows(page)).toHaveCount(1);
  await expect(page).toHaveURL(/dateFrom=2025-01-01&dateTo=2025-12-31/);
});

test('手機在面板裡選個股和日期，關掉後條件還在', async ({ authedPage: page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await open(page, [trade(1), trade(2, { stock_id: 'fake-AAPL', symbol: 'AAPL', stock_name: 'Apple', currency: 'USD' }), trade(3, { date: '2025-03-01' })]);
  await page.getByRole('main').getByRole('button', { name: '股票', exact: true }).click();
  await page.getByRole('dialog').getByRole('button', { name: /台積電/ }).click();
  await expect(page.getByRole('dialog')).toHaveCount(0);
  await expect(rows(page)).toHaveCount(2);
  await page.getByRole('main').getByRole('button', { name: '日期', exact: true }).click();
  await page.getByRole('dialog').getByRole('button', { name: '2026 年', exact: true }).click();
  await expect(rows(page)).toHaveCount(1);
  await page.waitForTimeout(500); // 面板收好以後也不能退回去
  await expect(page).toHaveURL(/stockId=fake-2330.*dateFrom=2026-01-01/);
  await page.getByRole('button', { name: '移除篩選：股票' }).click();
  await expect(rows(page)).toHaveCount(2);
});

test('隱藏金額時，合計、每股價格與報讀文字都不會漏出來', async ({ authedPage: page }) => {
  await open(page, [trade(1), trade(2, { type: 'sell', tax: 18 })]);
  for (const width of [1440, 390]) {
    await page.setViewportSize({ width, height: 844 });
    if (width === 1440) await page.getByRole('button', { name: /隱藏金額/ }).first().click();
    await expect(rows(page).first()).toContainText('買進 10 股');
    const spoken = await page.locator('main').evaluate((main) => [main.textContent, ...[...main.querySelectorAll('[aria-label],[title]')].map((node) => `${node.getAttribute('aria-label')} ${node.getAttribute('title')}`)].join('\n'));
    expect(spoken).not.toMatch(/600\.5|6,0\d\d|5,9\d\d/);
  }
});

test('舊書籤的個股、日期與頁數仍然有效', async ({ authedPage: page }) => {
  await open(page, Array.from({ length: 45 }, (_, i) => trade(i)), '/stocks/transactions?page=3&pageSize=20&stockId=fake-2330&dateFrom=2026-01-01');
  await expect(rows(page)).toHaveCount(5);
  await expect(page.getByText('第 3 頁，共 3 頁')).toBeVisible();
  await page.getByRole('button', { name: '上一頁' }).click();
  await expect(rows(page)).toHaveCount(20);
  await page.getByLabel('每頁幾筆').selectOption('100');
  await expect(rows(page)).toHaveCount(45);
});

test('三千筆也打得開，一次只畫一頁', async ({ authedPage: page }) => {
  await open(page, Array.from({ length: 3000 }, (_, i) => trade(i, { date: `20${26 - Math.floor(i / 300)}-0${9 - (i % 9)}-15` })));
  await expect(page.getByTestId('trade-sums')).toContainText('一共 3,000 筆');
  await expect(rows(page)).toHaveCount(50);
  await page.getByRole('button', { name: '下一頁' }).click();
  await expect(page.getByText('第 2 頁，共 60 頁')).toBeVisible();
});

test('修改一筆，改好後清單跟著更新；股利產生的只能看', async ({ authedPage: page, testUser }) => {
  const stock = await createE2EStock(testUser.id, { symbol: '2330', name: '台積電', market: 'TW' });
  await callApi(page, 'POST', '/api/stock-transactions', { stockId: stock.id, type: 'buy', date: '2026-12-01', shares: 1000, price: 600 });
  await callApi(page, 'POST', '/api/stock-dividends', { stockId: stock.id, date: '2026-12-10', cashDividend: 0, stockDividendShares: 50 });
  await page.goto('/stocks/transactions');
  await expect(rows(page)).toHaveCount(2);
  await rows(page).first().click();
  await expect(page.getByRole('dialog', { name: '買進 50 股' })).toContainText('請從股利紀錄修改');
  await page.keyboard.press('Escape');
  await rows(page).nth(1).click();
  const form = page.getByRole('dialog', { name: '編輯買進' });
  await form.getByLabel('股數').fill('900');
  await form.getByRole('button', { name: '存好修改' }).click();
  await expect(rows(page).nth(1)).toContainText('買進 900 股');
});

test('批次刪除：寫清楚幾筆多少錢；有一筆不行就全部不刪；條件一換就取消選取', async ({ authedPage: page, testUser }) => {
  const stock = await createE2EStock(testUser.id, { symbol: '2330', name: '台積電', market: 'TW' });
  for (const [type, date, shares] of [['buy', '2026-12-01', 1000], ['sell', '2026-12-10', 400], ['buy', '2026-12-11', 5]]) await callApi(page, 'POST', '/api/stock-transactions', { stockId: stock.id, type, date, shares, price: 100, fee: 0, tax: 0 });
  await page.goto('/stocks/transactions');
  await more(page, /選取多筆/);
  const bar = page.getByRole('region', { name: '已選取的紀錄' });
  await page.getByRole('checkbox').nth(2).check();
  await kind(page, '買進');
  await expect(bar).toHaveCount(0);
  await kind(page, '全部');
  await expect(bar).toHaveCount(0);

  // 只刪最早的買進，後面的賣出會變成負的。
  await more(page, /選取多筆/);
  await page.getByRole('checkbox').nth(2).check();
  await expect(bar).toContainText('已選 1 筆');
  await expect(bar).toContainText('100,000');
  await bar.getByRole('button', { name: '刪除', exact: true }).click();
  const confirm = page.getByRole('dialog', { name: '刪除這 1 筆買賣？' });
  await confirm.getByRole('button', { name: '刪除', exact: true }).click();
  await expect(confirm.getByRole('alert')).toContainText('持有量為負');
  await confirm.getByRole('button', { name: '取消' }).click();
  await expect(rows(page)).toHaveCount(3);

  await page.getByRole('checkbox').nth(1).check();
  await bar.getByRole('button', { name: '刪除', exact: true }).click();
  await page.getByRole('dialog', { name: '刪除這 2 筆買賣？' }).getByRole('button', { name: '刪除', exact: true }).click();
  await expect(page.getByText('已刪除 2 筆買賣')).toBeVisible();
  await expect(rows(page)).toHaveCount(1);
  await expect(bar).toHaveCount(0);
});

test('確認視窗開著時別處改過，就不刪', async ({ authedPage: page, testUser }) => {
  const stock = await createE2EStock(testUser.id, { symbol: '2330', name: '台積電', market: 'TW' });
  const made = await callApi<{ id: string }>(page, 'POST', '/api/stock-transactions', { stockId: stock.id, type: 'buy', date: '2026-12-01', shares: 1000, price: 100 });
  await page.goto('/stocks/transactions');
  const change = (shares: number) => page.request.put(`/api/stock-transactions/${made.id}`, { headers: { Origin: new URL(page.url()).origin }, data: { stockId: stock.id, type: 'buy', date: '2026-12-01', shares, price: 100 } });
  await rows(page).click();
  await page.getByRole('dialog', { name: '編輯買進' }).getByRole('button', { name: '刪除', exact: true }).click();
  const one = page.getByRole('dialog', { name: '刪除這筆紀錄？' });
  expect((await change(1200)).ok()).toBe(true);
  await one.getByRole('button', { name: '刪除', exact: true }).click();
  await expect(one.getByRole('alert')).toContainText('別的地方改過');
  await one.getByRole('button', { name: '取消' }).click();
  await expect(rows(page)).toContainText('買進 1,200 股');

  await more(page, /選取多筆/);
  await page.getByRole('checkbox').check();
  await page.getByRole('region', { name: '已選取的紀錄' }).getByRole('button', { name: '刪除', exact: true }).click();
  expect((await change(1300)).ok()).toBe(true);
  const many = page.getByRole('dialog', { name: '刪除這 1 筆買賣？' });
  await many.getByRole('button', { name: '刪除', exact: true }).click();
  await expect(many.getByRole('alert')).toContainText('都沒有刪');
  expect(await callApi<unknown[]>(page, 'GET', '/api/stock-transactions')).toHaveLength(1);
});

test('刪除時才發現帳本不在了，不能說已刪除', async ({ authedPage: page, testUser }) => {
  const stock = await createE2EStock(testUser.id, { symbol: '2330', name: '台積電', market: 'TW' });
  await callApi(page, 'POST', '/api/stock-transactions', { stockId: stock.id, type: 'buy', date: '2026-12-01', shares: 1000, price: 100 });
  await page.goto('/stocks/transactions');
  await rows(page).click();
  await page.getByRole('dialog', { name: '編輯買進' }).getByRole('button', { name: '刪除', exact: true }).click();
  const one = page.getByRole('dialog', { name: '刪除這筆紀錄？' });
  await expect(one).toBeVisible();
  // 剛被移出共用帳本。伺服器對不是成員的人一律回 404。
  await page.route(/\/api\/stock-transactions/, (route) => route.fulfill({ status: 404, json: { error: '找不到帳本或沒有存取權' } }));
  await one.getByRole('button', { name: '刪除', exact: true }).click();
  await expect(one.getByRole('alert')).toHaveText('找不到帳本或沒有存取權');
  await expect(page.getByText('已刪除')).toHaveCount(0);
});

test('匯出帶著選的日期，匯入連到匯入頁；讀不到時不會當成沒有紀錄', async ({ authedPage: page }) => {
  await open(page, [trade(1)], '/stocks/transactions?dateFrom=2026-01-01&dateTo=2026-12-31');
  const asked = page.waitForRequest(/\/api\/stock-transactions\/export\?/);
  await page.route(/\/export\?/, (route) => route.fulfill({ status: 200, contentType: 'text/csv', headers: { 'Content-Disposition': 'attachment; filename="trades.csv"' }, body: 'a' }));
  const file = page.waitForEvent('download');
  await more(page, /匯出 CSV/);
  expect(new URL((await asked).url()).search).toBe('?dateFrom=2026-01-01&dateTo=2026-12-31');
  expect((await file).suggestedFilename()).toBe('trades.csv');
  await more(page, /匯入 CSV/);
  await expect(page).toHaveURL(/\/settings\/export/);

  await page.unrouteAll();
  await page.route((url) => url.pathname === '/api/stock-transactions', (route) => route.fulfill({ status: 200, contentType: 'text/html', body: '<h1>維護中</h1>' }));
  await page.goto('/stocks/transactions');
  await expect(page.getByRole('main').getByRole('alert')).toBeVisible();
  await expect(page.getByText('還沒有買賣紀錄')).toHaveCount(0);
});

test('檢視者可以看明細，沒有新增、選取與匯入', async ({ authedPage: page }) => {
  await page.route((url) => url.pathname === '/api/ledgers', async (route) => {
    const reply = await route.fetch(), body = await reply.json();
    const ledgers = (Array.isArray(body) ? body : body.ledgers).map((ledger: object) => ({ ...ledger, role: 'viewer', canWrite: false }));
    return route.fulfill({ response: reply, json: Array.isArray(body) ? ledgers : { ...body, ledgers } });
  });
  await open(page, [trade(1, { type: 'sell', tax: 18, note: '調整部位' })]);
  await rows(page).click();
  const detail = page.getByRole('dialog', { name: '賣出 10 股' });
  await expect(detail).toContainText('調整部位');
  await expect(detail).toContainText('5,967');
  await page.keyboard.press('Escape');
  await expect(page.getByRole('main').getByRole('button', { name: '記買進' })).toHaveCount(0);
  await page.getByRole('main').getByRole('button', { name: '更多動作' }).click();
  await expect(page.getByRole('menuitem')).toHaveCount(1);
  await page.unrouteAll({ behavior: 'ignoreErrors' });
});
