// tests/e2e/portfolio-dividends.test.ts — 投資的股利分頁：已領、等入帳、預估，自動查股利，配股與再買進
import type { Page } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { callApi } from './support/api';
import { test, expect } from './support/fixtures';
import { SUNDAY, holding, portfolioOf } from './support/portfolio';
import { createE2EStock } from './support/testUser';

test.use({ viewport: { width: 1440, height: 900 }, timezoneId: 'America/New_York' });
test.beforeEach(async ({ authedPage: page }) => { await page.clock.setFixedTime(SUNDAY); });

const row = (id: string, date: string, cash: number, fields: object = {}) => ({
  id, stock_id: 'fake-2330', date, cash_dividend: cash, stock_dividend_shares: 0, reinvest: 0, reinvest_shares: 0, reinvest_price: 0, account_id: null, note: '',
  symbol: '2330', stock_name: '台積電', market: 'TW', currency: 'TWD', ...fields,
});
const ROWS = [
  row('a', '2026-12-31', 2430), row('b', '2026-09-17', 4800), row('c', '2026-06-18', 0, { stock_dividend_shares: 50 }),
  row('d', '2025-12-18', 900, { stock_id: 'fake-0050', symbol: '0050', stock_name: '元大台灣50' }), row('e', '2025-09-17', 100),
];
async function open(page: Page, dividends: object[] = ROWS, path = '/stocks/dividends') {
  await page.route((url) => url.pathname === '/api/stocks', (route) => route.fulfill({ json: portfolioOf([holding('2330', '台積電'), holding('0050', '元大台灣50', { totalShares: 250 })]) }));
  await page.route((url) => url.pathname === '/api/stock-dividends', (route) => (route.request().method() === 'GET' ? route.fulfill({ json: dividends }) : route.fallback()));
  // 0050 去年 12 月有 100 股，現在 250 股。
  await page.route((url) => url.pathname === '/api/stock-transactions', (route) => route.fulfill({ json: [{ id: 't', stock_id: 'fake-0050', type: 'buy', date: '2025-01-02', shares: 100, price: 50, fee: 0, tax: 0 }] }));
  await page.goto(path);
}

test('先寫已領與還會領多少，三種狀態分開，換一年也看得到', async ({ authedPage: page }, testInfo) => {
  await open(page);
  const year = page.getByTestId('dividend-year');
  await expect(page.getByTestId('dividend-received')).toHaveText('NT$4,800');
  await expect(year).toContainText('2026 年已領');
  await expect(year).toContainText('預計還會領 4,680'); // 等入帳 2,430 ＋ 預估 900 × 250 ÷ 100
  const chart = page.getByRole('slider');
  await expect(chart).toHaveAttribute('aria-valuetext', /2026 年 12 月，已領 .+等入帳 2,430，預估 2,250/);
  await expect(page.getByText('不是公司公告的')).toBeVisible();
  const list = page.getByTestId('dividends');
  await expect(list.locator('[data-dividend="a"]')).toContainText('等入帳');
  await expect(list.locator('[data-dividend="c"]')).toContainText('配股 50 股');
  await expect(list.locator('[data-dividend]')).toHaveCount(3);
  await assertNoSeriousA11yViolations(page, testInfo, 'stock-dividends');

  await page.getByRole('button', { name: '前一年' }).click();
  await expect(page.getByTestId('dividend-received')).toHaveText('NT$1,000');
  await expect(page).toHaveURL(/year=2025/);
  await expect(year).not.toContainText('預計還會領');
  await page.getByRole('searchbox').fill('0050');
  await expect(list.locator('[data-dividend]')).toHaveCount(1);
  await expect(year).toHaveCount(0);
});

test('隱藏金額時，合計、長條與報讀文字都不會漏出來', async ({ authedPage: page }) => {
  await open(page);
  await page.getByRole('button', { name: /隱藏金額/ }).first().click();
  await expect(page.getByTestId('dividend-received')).not.toContainText('4,800');
  await expect(page.getByRole('slider')).not.toHaveAttribute('aria-valuetext', /2,430/);
  expect(await page.getByRole('main').innerText()).not.toMatch(/4,800|2,430|4,680/);
});

test('自動查股利：寫補了幾筆，要確認的先列五筆再展開；沒收到結果不說失敗', async ({ authedPage: page }) => {
  let reply: object = { json: { synced: 3, skipped: 2, needsReview: 7, errors: Array.from({ length: 7 }, (_, i) => `2330 第 ${i + 1} 項要確認`) } };
  await page.route('**/api/stock-dividends/sync', (route) => route.fulfill(reply));
  await open(page);
  await page.getByRole('button', { name: '開始查' }).click();
  await expect(page.getByText('補了 3 筆股利，略過 2 筆')).toBeVisible();
  const reviews = page.getByTestId('dividend-reviews');
  await expect(reviews.getByRole('listitem')).toHaveCount(5);
  await reviews.getByRole('button', { name: '看全部 7 筆' }).click();
  await expect(reviews.getByRole('listitem')).toHaveCount(7);

  // 換到別的分頁再回來，結果還在。
  await page.getByRole('navigation', { name: '投資' }).getByRole('link', { name: '交易' }).click();
  await expect(page).toHaveURL(/transactions/);
  await page.getByRole('navigation', { name: '投資' }).getByRole('link', { name: '股利' }).click();
  await expect(reviews).toContainText('7 筆要你確認');

  reply = { status: 504, body: '' };
  await page.getByRole('button', { name: '開始查' }).click();
  await expect(page.getByText('還沒收到結果，伺服器可能還在查')).toBeVisible();
});

test('從股利頁記股利：要選哪一檔；配股與再買進照樣記得下來，刪除會說一起刪掉什麼', async ({ authedPage: page, testUser }) => {
  const account = await callApi<{ id: string }>(page, 'POST', '/api/accounts', { name: 'E2E 交割戶', initialBalance: 0, currency: 'TWD', accountType: '銀行', category: 'bank' });
  const stock = await createE2EStock(testUser.id, { symbol: '2330', name: '台積電', market: 'TW' });
  await createE2EStock(testUser.id, { symbol: '0050', name: '元大台灣50', market: 'TW' });
  await callApi(page, 'POST', '/api/stock-transactions', { stockId: stock.id, type: 'buy', date: '2026-01-05', shares: 1000, price: 600 });
  await page.goto('/stocks/dividends');
  await page.getByRole('main').getByRole('button', { name: '記股利' }).first().click();
  const form = page.getByRole('dialog', { name: '記股利' });
  await form.getByLabel(/^現金股利/).fill('6500');
  await form.getByRole('button', { name: '存好' }).click();
  await expect(form).toContainText('選一檔股票');
  await form.getByLabel('股票', { exact: true }).selectOption(stock.id);
  await form.getByLabel(/帳戶/).selectOption(account.id);
  await form.getByLabel(/^配股/).fill('20');
  await form.getByRole('switch', { name: '用股利再買進' }).check();
  await form.getByLabel('買進股數').fill('10');
  await form.getByLabel('每股價格').fill('640');
  await form.getByRole('button', { name: '存好' }).click();
  await expect(form).toHaveCount(0);
  const saved = page.locator('[data-dividend]');
  await expect(saved).toContainText('配股 20 股');
  await expect(saved).toContainText('再投入買 10 股，每股 640');
  await expect(page.getByTestId('dividend-received')).toHaveText('NT$6,500');

  await saved.getByRole('button').click();
  await page.getByRole('dialog', { name: '編輯股利' }).getByRole('button', { name: '刪除', exact: true }).click();
  const confirm = page.getByRole('dialog', { name: '刪除這筆紀錄？' });
  await expect(confirm).toContainText('入款帳戶的餘額會扣回');
  await expect(confirm).toContainText('買進也會一起刪掉');
  await confirm.getByRole('button', { name: '刪除', exact: true }).click();
  await expect(page.getByText('還沒有股利紀錄')).toBeVisible();
  expect(await callApi<unknown[]>(page, 'GET', '/api/stock-transactions')).toHaveLength(1);
});

test('從股利頁存檔沒收到回應，不會變兩筆', async ({ authedPage: page, testUser }) => {
  const account = await callApi<{ id: string }>(page, 'POST', '/api/accounts', { name: 'E2E 交割戶', initialBalance: 0, currency: 'TWD', accountType: '銀行', category: 'bank' });
  await createE2EStock(testUser.id, { symbol: '2330', name: '台積電', market: 'TW' });
  let posts = 0;
  await page.route((url) => url.pathname === '/api/stock-dividends', async (route) => {
    if (route.request().method() !== 'POST') return route.fallback();
    posts += 1;
    expect(route.request().postDataJSON().clientRef).toMatch(/^[a-f0-9]{32}$/);
    await route.fetch();
    return route.fulfill({ status: 504, body: '' });
  });
  await page.goto('/stocks/dividends');
  await page.getByRole('main').getByRole('button', { name: '記股利' }).first().click();
  const form = page.getByRole('dialog', { name: '記股利' });
  await form.getByLabel(/^現金股利/).fill('500');
  await form.getByLabel(/帳戶/).selectOption(account.id);
  await form.getByRole('button', { name: '存好' }).click();
  await expect(page.getByText(/剛才那次已經存好了/)).toBeVisible();
  expect(posts).toBe(1);
  expect(await callApi<unknown[]>(page, 'GET', '/api/stock-dividends')).toHaveLength(1);
});
