// tests/e2e/consistency-pages.test.ts — 網頁和 App 說一樣的話：順序、正負號、用詞、按得到的大小、讀取時不跳動
import type { Locator, Page } from '@playwright/test';
import { newAccount } from './support/accountPage';
import { callApi } from './support/api';
import { query } from './support/db';
import { expect, test } from './support/fixtures';
import { createE2EExpenseCategory, createE2EStock } from './support/testUser';

const NOW = new Date('2026-12-24T04:00:00Z'); // 臺北 2026-12-24 中午
const rule = (page: Page, body: object) => callApi(page, 'POST', '/api/recurring', { type: 'expense', amount: 100, currency: 'TWD', fxRate: 1, categoryId: null, accountId: null, frequency: 'monthly', startDate: '2036-01-05', note: '', ...body });
const asViewer = (page: Page) => page.route('**/api/ledgers', async (route) => {
  if (route.request().method() !== 'GET') return route.fallback();
  const response = await route.fetch();
  return route.fulfill({ response, json: (await response.json()).map((row: object) => ({ ...row, role: 'viewer', canWrite: false })) });
});
async function tall(target: Locator) {
  await expect(target).toBeVisible();
  const box = (await target.boundingBox())!;
  expect(Math.min(box.width, box.height), `可以按的範圍是 ${Math.round(box.width)}×${Math.round(box.height)}`).toBeGreaterThanOrEqual(44);
}

test('帳戶照種類排：銀行、現金、電子錢包；還款在信用卡那一組', async ({ authedPage: page }) => {
  await newAccount(page, '悠遊付', { category: 'virtual_wallet' });
  await newAccount(page, '錢包', { category: 'cash' });
  await newAccount(page, '薪轉戶', { category: 'bank', initialBalance: 50000 });
  await newAccount(page, '交割戶', { category: 'securities' });
  await newAccount(page, '玉山卡', { category: 'credit_card', initialBalance: -1200 });
  await page.goto('/finance/accounts');
  const cash = page.locator('[data-account-group="cash"]');
  await expect(cash.getByRole('listitem').first()).toContainText('薪轉戶');
  const names = await cash.getByRole('listitem').allInnerTexts();
  expect(names.map((text) => text.split('\n')[0]).filter((name) => ['悠遊付', '錢包', '薪轉戶'].includes(name))).toEqual(['薪轉戶', '錢包', '悠遊付']);
  await expect(cash).toContainText('電子錢包');
  await page.locator('[data-account-group="cards"]').getByRole('button', { name: '信用卡還款' }).click();
  await expect(page.getByRole('dialog', { name: '信用卡還款' }).getByRole('button', { name: '全部 1,200' })).toBeVisible();
});

test('固定收支：金額有正負號，同一天收入在前，明年初的日期不寫年份，不寫把握幾成', async ({ authedPage: page }) => {
  await page.clock.setFixedTime(NOW);
  for (const [note, type, amount] of [['房租', 'expense', 18000], ['薪水', 'income', 68500]] as const) await rule(page, { note, type, amount });
  // 伺服器用真正的時間，下次的日期改成測試裡的時間。
  await page.route('**/api/recurring', async (route) => {
    const response = await route.fetch();
    return route.fulfill({ response, json: (await response.json()).map((row: { note: string }) => ({ ...row, startDate: '2026-01-05', nextDate: '2027-01-05' })) });
  });
  await page.route('**/api/recurring/suggestions', (route) => route.fulfill({ json: { enabled: true, suggestions: [{ signature: 's', type: 'expense', amount: 390, frequency: 'monthly', occurrences: 4, lastDate: '2026-12-08', confidence: 0.6, sampleNote: '影音' }] } }));
  await page.goto('/finance/recurring');
  const list = page.getByRole('region', { name: '接下來', exact: true });
  await expect(list.getByRole('listitem')).toHaveText([/薪水.*1 月 5 日.*\+68,500/, /房租.*1 月 5 日.*−18,000/]);
  await expect(list).not.toContainText('2027');
  await expect(page.getByText('接下來 7 天')).toBeVisible();
  const found = page.getByRole('region', { name: '可能是固定收支' });
  await expect(found).toContainText('−390');
  await expect(found).not.toContainText('把握');
});

test('存錢目標的長條用文字色；高對比時還看得到填滿與今天的刻度', async ({ authedPage: page, testUser, baseURL }) => {
  const category = await createE2EExpenseCategory(testUser.id, '測試餐飲'), account = await newAccount(page, '旅遊基金', { initialBalance: 30000 });
  await callApi(page, 'POST', '/api/goals', { name: '日本旅遊', targetAmount: 60000, targetDate: '2028-06-30', accountId: account, categoryId: null });
  const reply = await page.request.post('/api/budgets', { headers: { Origin: new URL(baseURL!).origin }, data: { yearMonth: '2026-12', categoryId: category, amount: 5000 } });
  expect(reply.ok()).toBe(true);
  await page.goto('/finance/goals');
  const bar = page.getByRole('progressbar', { name: '日本旅遊的進度' });
  await expect(bar).toHaveAttribute('data-tone', 'text');
  await page.emulateMedia({ forcedColors: 'active' });
  const look = (target: Locator, part: string) => target.evaluate((node, selector) => [getComputedStyle(node.querySelector(selector)!).backgroundColor, getComputedStyle(document.body).backgroundColor], part);
  const [fill, ground] = await look(bar, '.ui-progress-fill');
  expect(fill).not.toBe(ground);
  await page.clock.setFixedTime(NOW);
  await page.goto('/finance/budget');
  const [mark, behind] = await look(page.getByRole('progressbar').first(), '.ui-progress-mark');
  expect(mark).not.toBe(behind);
});

test('股票交易：美股的合計寫清楚是美元，手機上每股價格也有幣別', async ({ authedPage: page, testUser }) => {
  const tw = await createE2EStock(testUser.id, { symbol: '2330', name: '台積電', market: 'TW' }), us = await createE2EStock(testUser.id, { symbol: 'VOO', name: 'VOO', market: 'US' });
  await query("UPDATE stocks SET currency = 'USD' WHERE id = $1", [us.id]);
  await callApi(page, 'POST', '/api/stock-transactions', { stockId: tw.id, type: 'buy', date: '2026-12-01', shares: 10, price: 600, accountId: null });
  await callApi(page, 'POST', '/api/stock-transactions', { stockId: us.id, type: 'buy', date: '2026-12-02', shares: 2, price: 623.89, accountId: null });
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto('/stocks/transactions');
  const sums = page.getByTestId('trade-sums');
  await expect(sums.getByText('買進', { exact: true })).toHaveCount(1);
  await expect(sums.getByText('買進（美元）', { exact: true })).toHaveCount(1);
  await expect(page.locator('[data-trade]').filter({ hasText: 'VOO' })).toContainText(/每股\s*US\$623\.89/);
});

test('小字的連結按得到的範圍至少 44', async ({ authedPage: page, testUser, baseURL }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await newAccount(page, '薪轉戶', { initialBalance: 50000 });
  const stock = await createE2EStock(testUser.id, { symbol: '2330', name: '台積電', market: 'TW' });
  await callApi(page, 'POST', '/api/stock-transactions', { stockId: stock.id, type: 'buy', date: '2026-12-01', shares: 10, price: 600, accountId: null });
  await callApi(page, 'POST', '/api/stocks/batch-price', { updates: [{ stockId: stock.id, currentPrice: 650 }] });
  await page.goto('/finance/accounts');
  await tall(page.getByRole('link', { name: '股票市值' }));

  await callApi(page, 'POST', '/api/repayment-plans', { name: '信貸', principal: 120000, annualRatePercent: 6, periods: 12, startDate: '2027-01-05' });
  await page.goto('/finance/goals');
  await tall(page.getByRole('link', { name: '到固定收支設定每月自動記帳' }));

  await rule(page, { note: '房租', amount: 18000 });
  const month = new Date(Date.now() + 8 * 3_600_000).toISOString().slice(0, 7);
  expect((await page.request.post('/api/budgets', { headers: { Origin: new URL(baseURL!).origin }, data: { yearMonth: month, categoryId: null, amount: 45000 } })).ok()).toBe(true);
  await page.goto('/finance/recurring');
  await tall(page.getByRole('link', { name: '占總預算的 40%' }));
});

test('設定的用詞和 App 相同；常用幣別存得住，台幣拿不掉', async ({ authedPage: page }) => {
  await page.goto('/settings/account');
  await expect(page.getByRole('main').getByRole('link', { name: '帳本與成員', exact: true })).toBeAttached();
  await expect(page.getByRole('button', { name: /^預設幣別/ })).toContainText('台幣 TWD');
  const row = page.getByRole('button', { name: /^常用幣別/ });
  await expect(row).toContainText('TWD');
  await row.click();
  const sheet = page.getByRole('dialog', { name: '常用幣別' });
  await expect(sheet.getByText('台幣 TWD')).toBeVisible();
  await expect(sheet.getByRole('button', { name: '台幣 TWD' })).toHaveCount(0);
  await sheet.getByRole('button', { name: '日圓 JPY' }).click();
  await expect(sheet.getByRole('button', { name: '日圓 JPY' })).toHaveAttribute('aria-pressed', 'true');
  await sheet.getByRole('button', { name: '存好' }).click();
  await expect(sheet).toHaveCount(0);
  await expect(row).toContainText('TWD、JPY');
  expect((await callApi<{ pinnedCurrencies: string[] }>(page, 'GET', '/api/user/settings/pinned-currencies')).pinnedCurrencies).toEqual(['TWD', 'JPY']);

  // 別台裝置剛改過時不能蓋掉。
  await row.click();
  await sheet.getByRole('button', { name: '美元 USD' }).click();
  await callApi(page, 'PUT', '/api/user/settings/pinned-currencies', { pinnedCurrencies: ['TWD', 'EUR'] });
  await sheet.getByRole('button', { name: '存好' }).click();
  await expect(sheet.getByRole('alert')).toBeVisible();
  expect((await callApi<{ pinnedCurrencies: string[] }>(page, 'GET', '/api/user/settings/pinned-currencies')).pinnedCurrencies).toEqual(['TWD', 'EUR']);

  await page.goto('/settings/notifications');
  await expect(page.getByRole('heading', { name: '定期寄送報表' })).toBeVisible();
  await expect(page.getByRole('main')).not.toContainText('報表信');
});

test('每個大分類一張卡，子分類在同一張裡', async ({ authedPage: page, testUser }) => {
  const parent = await createE2EExpenseCategory(testUser.id, '測試甲');
  await createE2EExpenseCategory(testUser.id, '測試小項', parent);
  await createE2EExpenseCategory(testUser.id, '測試乙');
  await page.goto('/finance/categories');
  const card = (name: string) => page.locator('[data-categories] section').filter({ has: page.getByRole('button', { name }) });
  await expect(card('測試甲')).toHaveCount(1);
  await expect(card('測試甲')).toContainText('測試小項');
  await expect(card('測試甲')).not.toContainText('測試乙');
});

test('檢視者看到空的頁面，只說「還沒有」', async ({ authedPage: page }) => {
  await asViewer(page);
  for (const [path, text] of [['/finance/goals', '還沒有貸款'], ['/finance/recurring', '還沒有固定收支'], ['/stocks/settings', '這本帳本還沒有定期定額'], ['/stocks/transactions', '還沒有'], ['/stocks/realized', '還沒有']] as const) {
    await page.goto(path);
    await expect(page.getByRole('main').getByText(text).first()).toBeVisible();
    await expect(page.getByRole('main')).not.toContainText(/填上|設定一次|到了那天就|記下第一筆|賣出股票後/);
  }
  await page.unrouteAll({ behavior: 'ignoreErrors' });
});

for (const [name, path, ready] of [
  ['帳號', '/settings/account', '登入紀錄'], ['通知', '/settings/notifications', '定期寄送報表'], ['後台', '/settings/admin', '服務'],
] as const) {
  test(`${name}讀取時畫面不會跳`, async ({ authedPage: page, testUser }) => {
    await query("UPDATE users SET is_admin = 1, admin_role = 'super' WHERE id = $1", [testUser.id]);
    await page.setViewportSize({ width: 390, height: 844 });
    await page.addInitScript(() => {
      const seen: { value: number; from: string[] }[] = [];
      (window as unknown as { shifts: typeof seen }).shifts = seen;
      new PerformanceObserver((list) => {
        for (const entry of list.getEntries() as unknown as { value: number; hadRecentInput: boolean; sources: { node: Element | null; previousRect: DOMRect; currentRect: DOMRect }[] }[]) {
          if (!entry.hadRecentInput) seen.push({ value: entry.value, from: entry.sources.map(({ node, previousRect, currentRect }) => `${(node?.textContent ?? '').slice(0, 20)} ${Math.round(previousRect.y)}+${Math.round(previousRect.height)}→${Math.round(currentRect.y)}+${Math.round(currentRect.height)}`) });
        }
      }).observe({ type: 'layout-shift', buffered: true });
    });
    await page.route('**/api/**', async (route) => { await new Promise((done) => setTimeout(done, 350)); await route.fallback(); });
    await page.goto(path);
    await expect(page.getByRole('main').getByRole('heading', { name: ready }).first()).toBeVisible();
    await page.waitForLoadState('networkidle');
    const shifts = await page.evaluate(() => (window as unknown as { shifts: { value: number; from: string[] }[] }).shifts);
    expect(shifts.reduce((sum, { value }) => sum + value, 0), JSON.stringify(shifts, null, 1)).toBeLessThan(0.05);
    await page.unrouteAll({ behavior: 'ignoreErrors' });
  });
}
