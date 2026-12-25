// tests/e2e/portfolio-results.test.ts — 已賣出損益、績效與 K 線
import type { Page } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { test, expect } from './support/fixtures';
import { candles, holding, portfolioOf } from './support/portfolio';

// 臺北已經是 2027 年，瀏覽器還在 2026 年。
const NEW_YEAR = new Date('2026-12-31T23:30:00Z');
test.use({ viewport: { width: 1440, height: 900 }, timezoneId: 'America/Los_Angeles' });
test.beforeEach(async ({ authedPage: page }) => { await page.clock.setFixedTime(NEW_YEAR); });

const sale = (id: string, fields: object = {}) => ({
  transactionId: id, sellDate: '2026-06-11', stockId: 'fake-2330', market: 'TW', currency: 'TWD', symbol: '2330', name: '台積電', shares: 20, sellPrice: 1390.5, costPrice: 1029.52, feeAndTax: 123,
  totalCost: 20_590, totalCostTwd: 20_590, realizedPL: 7087, realizedPLTwd: 7087, returnRate: 34.42, ...fields,
});
const SALES = [
  sale('a', { sellDate: '2027-01-01', realizedPL: 1000, realizedPLTwd: 1000, totalCost: 10_000, totalCostTwd: 10_000, returnRate: 10 }), sale('b'),
  sale('c', { stockId: 'fake-2603', symbol: '2603', name: '長榮', realizedPL: -1135, realizedPLTwd: -1135, totalCost: 82_972, totalCostTwd: 82_972, returnRate: -1.37 }),
  sale('d', { stockId: 'fake-AAPL', symbol: 'AAPL', name: 'Apple', market: 'US', currency: 'USD', sellDate: '2025-03-03', realizedPL: 100, realizedPLTwd: 100, totalCost: 900, totalCostTwd: 900, returnRate: 11.11 }),
];
async function stocks(page: Page, rate = 32) {
  await page.route((url) => url.pathname === '/api/stocks', (route) => route.fulfill({ json: portfolioOf([holding('2330', '台積電'), holding('2603', '長榮'), holding('AAPL', 'Apple', { market: 'US', currency: 'USD', fxRateToTwd: rate })]) }));
}
const by = (page: Page, name: string) => page.getByRole('radiogroup', { name: '怎麼看' }).getByText(name, { exact: true }).click();

test('已賣出損益依個股、年份、每一筆看，今年照帳本的時區', async ({ authedPage: page }, testInfo) => {
  await stocks(page);
  await page.route('**/api/stock-realized-pl', (route) => route.fulfill({ json: { entries: SALES.slice(0, 3), summary: {} } }));
  await page.goto('/stocks/realized');
  const summary = page.getByTestId('realized-summary');
  await expect(summary).toContainText('+6,952');
  await expect(summary).toContainText('6.12%');
  await expect(summary.locator('dl > div').first()).toHaveText('今年+1,000');
  await expect(page.locator('[data-group]')).toHaveText([/台積電.*賣出 2 次.*\+8,087/, /長榮.*−1,135/]);
  await assertNoSeriousA11yViolations(page, testInfo, 'stock-realized');

  await by(page, '依年份');
  await expect(page.locator('[data-group]')).toHaveText([/2027 年.*\+1,000/, /2026 年.*\+5,952/]);
  await page.locator('[data-group="2026"]').getByRole('button').click();
  await expect(summary).toContainText('2026 年已賣出損益');
  await expect(summary).toContainText('+5,952');
  await by(page, '每一筆');
  await expect(page).toHaveURL(/by=sale/);
  const row = page.locator('[data-sale="b"]');
  for (const text of ['6/11', '20 股', '1,390.50', '1,029.52', '123', '+7,087', '34.42%']) await expect(row).toContainText(text);
  await expect(row.getByRole('link')).toHaveAttribute('href', '/stocks/portfolio?stock=fake-2330');
});

test('沒有匯率的外幣不混進台幣合計；舊書籤的個股篩選還在', async ({ authedPage: page }) => {
  await stocks(page, 1);
  await page.route('**/api/stock-realized-pl', (route) => route.fulfill({ json: { entries: SALES, summary: { totalRealizedPLTwd: 7052 } } }));
  await page.goto('/stocks/realized');
  await expect(page.getByTestId('realized-summary')).toContainText('+6,952');
  await expect(page.getByTestId('realized-summary')).toContainText('不含 USD 的股票');
  await expect(page.locator('[data-group="AAPL"]')).toContainText('+US$100.00');
  await page.goto('/stocks/realized?stockId=fake-2603');
  await expect(page.locator('[data-group]')).toHaveCount(1);
  await expect(page.getByTestId('realized-summary')).toContainText('−1,135');
});

const report = (fields: object = {}) => ({
  period: {}, market: 'TW', currency: 'TWD',
  summary: { startValue: '640000.00', endValue: '1102000.00', contributions: '391000.00', withdrawals: '81837.00', netFlow: '309163.00', totalGain: '152837.00', realizedPl: '5952.00', unrealizedChange: '127960.00', dividends: '18925.00', feesAndTaxes: '1086.00' },
  xirr: { status: 'ok', rate: '0.1834' }, twr: { status: 'ok', twr: '0.1922' }, benchmark: { available: true, meta: { symbol: '0050' }, reason: null, return: '0.2242', difference: '-0.0320' },
  trend: [{ date: '2025-12-31', marketValue: '640000', netContributions: '0' }, { date: '2026-06-30', marketValue: null, netContributions: '200000' }, { date: '2027-01-01', marketValue: '1102000', netContributions: '309163' }],
  flows: [{ date: '2026-03-10', kind: 'buy', stockId: 'fake-2330', symbol: '2330', direction: 'in', amount: '54327' }, { date: '2026-06-18', kind: 'drip-residual', stockId: 'fake-2330', symbol: '2330', direction: 'out', amount: '250' }],
  missingPrices: [], fx: { status: 'identity', baseCurrency: 'TWD' }, availableCurrencies: ['TWD', 'USD', 'JPY'], ...fields,
});

test('績效先說比 0050 多賺或少賺，名詞有白話說明，期間與市場都能換', async ({ authedPage: page }, testInfo) => {
  await stocks(page);
  const asked: URLSearchParams[] = [];
  await page.route(/\/api\/stock-performance/, (route) => { asked.push(new URL(route.request().url()).searchParams); return route.fulfill({ json: report() }); });
  await page.goto('/stocks/performance');
  await expect(page.getByTestId('verdict')).toContainText('比 0050 少賺 3.2 個百分點');
  await expect(page.getByTestId('verdict')).toContainText('你 +19.22%，0050 +22.42%');
  expect(Object.fromEntries(asked[0])).toEqual({ market: 'TW', from: '2026-01-01', to: '2027-01-01' });
  await expect(page.getByText('年化報酬率（XIRR）')).toBeVisible();
  await expect(page.getByTestId('breakdown')).toContainText('+152,837');
  await expect(page.getByTestId('flows')).toContainText('台積電');
  await expect(page.getByTestId('flows')).toContainText('6/18・股利');
  await expect(page.getByRole('slider')).toHaveAttribute('aria-valuetext', /市值 1,102,000.*投入的錢 949,163/);
  await assertNoSeriousA11yViolations(page, testInfo, 'stock-performance');

  await page.getByRole('radiogroup', { name: '期間' }).getByText('今年').click();
  await page.getByRole('radiogroup', { name: '市場' }).getByText('美股').click();
  await page.getByLabel('換算成').selectOption('JPY');
  await expect.poll(() => Object.fromEntries(asked.at(-1)!)).toEqual({ market: 'US', from: '2027-01-01', to: '2027-01-01', baseCurrency: 'JPY' });
  await page.getByRole('button', { name: '自訂' }).click();
  const sheet = page.getByRole('dialog', { name: '自訂期間' });
  await sheet.getByLabel('從哪一天').fill('2020-01-01');
  await expect(sheet).toContainText('一次最多看 3 年');
  await sheet.getByLabel('從哪一天').fill('2026-07-01');
  await sheet.getByRole('button', { name: '看這段期間' }).click();
  await expect.poll(() => asked.at(-1)!.get('from')).toBe('2026-07-01');
});

test('大盤查不到、缺收盤價、讀取失敗分開說，匯出帶同樣的條件', async ({ authedPage: page }) => {
  await stocks(page);
  let answer: object = { status: 500, json: { error: 'x' } };
  await page.route(/\/api\/stock-performance/, (route) => route.fulfill(route.request().url().includes('format=') ? { status: 200, contentType: 'text/csv', headers: { 'Content-Disposition': 'attachment; filename="p.csv"' }, body: 'a' } : answer));
  await page.goto('/stocks/performance');
  const failed = page.getByRole('main').getByRole('alert');
  await expect(failed).toBeVisible();
  answer = { json: report({ benchmark: { available: false, meta: { symbol: '0050' }, reason: 'fetch-failed', return: null, difference: null }, missingPrices: [{ date: '2026-03-02', symbol: '6488' }], xirr: { status: 'unavailable' } }) };
  await failed.getByRole('button', { name: '再試一次' }).click();
  await expect(page.getByTestId('verdict')).toContainText('總共賺了 NT$152,837');
  await expect(page.getByTestId('verdict')).toContainText('暫時查不到 0050 的股價');
  await expect(page.getByTestId('missing-prices')).toContainText('6488（2026/03/02）');
  const file = page.waitForEvent('download');
  await page.getByRole('main').getByRole('button', { name: '更多動作' }).click();
  await page.getByRole('menuitem', { name: /匯出 Excel/ }).click();
  expect((await file).url()).toMatch(/^blob:/);
});

test('K 線可以換日週月、用鍵盤看每一根、看表格', async ({ authedPage: page }) => {
  await stocks(page);
  await page.route(/\/api\/stock-(transactions|dividends)\?/, (route) => route.fulfill({ json: [] }));
  await page.route(/\/api\/stocks\/[^/]+\/history/, (route) => route.fulfill({ json: { candles: candles(), transactions: [{ id: 't', date: '2026-12-18', type: 'buy', shares: 30, price: 1460 }] } }));
  await page.goto('/stocks/portfolio?stock=fake-2330');
  await page.getByRole('main').getByRole('button', { name: '更多動作' }).click();
  await page.getByRole('menuitem', { name: 'K 線圖' }).click();
  const dialog = page.getByRole('dialog', { name: /台積電 2330 · 歷史 K 線/ }), chart = dialog.getByRole('slider');
  await expect(chart).toHaveAttribute('aria-valuetext', '2026/12/18，開盤 1,465.50，最高 1,467.50，最低 1,463.50，收盤 1,465.50，買進 30 股 × 1,460');
  await chart.focus();
  await chart.press('ArrowLeft');
  await expect(chart).toHaveAttribute('aria-valuetext', /^2026\/12\/17/);
  await dialog.getByRole('radiogroup', { name: 'K 線週期' }).getByText('月', { exact: true }).click();
  await expect(chart).toHaveAttribute('aria-valuemax', '9');
  await dialog.getByRole('button', { name: '看表格' }).click();
  await expect(dialog.getByRole('row').nth(1)).toContainText('買進 30 股');
});
