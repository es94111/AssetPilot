// tests/e2e/review71.test.ts — 審查 71 找到的問題，每個測試證明一個，修好以前會失敗
import type { Page } from '@playwright/test';
import { accountNamed, newAccount } from './support/accountPage';
import { callApi, importInvoice, updateInvoice } from './support/api';
import { query } from './support/db';
import { expect, test } from './support/fixtures';
import { createE2EExpenseCategory, createE2EStock, createE2ETransaction } from './support/testUser';
import { openHere, pickAnyCategory, saveButton } from './support/transactionForm';

/** 臺北的今天往後幾天，和伺服器相同。 */
const later = (days = 0) => new Date(Date.now() + 8 * 3_600_000 + days * 86_400_000).toISOString().slice(0, 10);
const nextMonth = () => { const [year, month] = later().split('-').map(Number); return new Date(Date.UTC(year, month, 5)).toISOString().slice(0, 10); };
interface Home { expense: number; netWorth: { total: number; missingRates: string[] }; upcoming: { items: unknown[] } }
interface Rule { id: string; note: string; amount: number }
const rules = (page: Page) => callApi<Rule[]>(page, 'GET', '/api/recurring');
const booked = async (page: Page) => (await callApi<{ data: { amount: number }[] }>(page, 'GET', '/api/transactions')).data.map(({ amount }) => Number(amount));
/** 年度月表最近一個月的總資產，畫面寫的是現在。 */
const boardWorth = async (page: Page) => {
  await page.goto('/finance/info-board');
  return page.getByRole('table', { name: /每月資產與負債$/ }).getByRole('row', { name: /^總資產(?!月)/ }).locator('td[data-now]').innerText();
};

async function newRule(page: Page, amount: string, date?: string) {
  await page.goto('/finance/recurring');
  await page.getByRole('button', { name: '新增固定收支' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByRole('textbox', { name: '金額' }).fill(amount);
  if (date) await dialog.getByLabel('起始日期').fill(date);
  await dialog.getByLabel('名稱').fill('影音');
  return dialog;
}

// ── 同一個數字在不同地方要一樣 ──

test('台幣信用卡刷外幣：這一期刷了多少要和欠款一樣是台幣，不能把 100 美元當成 100 元', async ({ authedPage: page }) => {
  const card = await newAccount(page, '出國卡', { category: 'credit_card', statementClosingDay: 31 });
  await callApi(page, 'POST', '/api/transactions', { type: 'expense', date: later(), amount: 100, currency: 'USD', fxRate: 32, fxFee: 0, accountId: card, categoryId: null, note: '飯店' });
  expect((await accountNamed(page, '出國卡')).balance).toBe(-3200);
  await page.goto('/finance/accounts');
  const row = page.locator('[data-account]').filter({ hasText: '出國卡' });
  await expect(row).toContainText('3,200');
  await expect(row.getByText('這一期刷了')).toHaveText('這一期刷了 3,200');
});

test('發票拆成兩類時，分類預算用了多少要和首頁、報表的同一類相同', async ({ authedPage: page, testUser }) => {
  const date = later(), yearMonth = date.slice(0, 7);
  const food = await createE2EExpenseCategory(testUser.id, '審查餐飲'), home = await createE2EExpenseCategory(testUser.id, '審查家用');
  const transactionId = await createE2ETransaction(testUser.id, { date, amount: 1000, originalAmount: 1000, categoryId: food, note: '大賣場' });
  const invoice = await importInvoice(testUser.id, {
    number: 'AB00150171', issueDate: date, seller: '大賣場', total: 1000,
    items: [{ name: '便當', quantity: '1', unitPrice: '600', subtotal: '600' }, { name: '衛生紙', quantity: '1', unitPrice: '400', subtotal: '400' }],
  });
  const { items } = await updateInvoice(page, invoice, { transactionId });
  await updateInvoice(page, invoice, { allocationMethod: 'manual', voucherAmount: 0, items: items.map(({ id }, i) => ({ id, categoryId: i ? home : food, manualAmount: i ? 400 : 600 })) });
  await callApi(page, 'POST', '/api/budgets', { categoryId: food, amount: 5000, yearMonth });
  const report = await callApi<{ categoryBreakdown: { parentId: string; total: number }[] }>(page, 'GET', `/api/reports?type=expense&from=${date}&to=${date}`);
  expect(report.categoryBreakdown.find(({ parentId }) => parentId === food)?.total).toBe(600);

  await page.goto('/finance/budget');
  await expect(page.locator('[data-budget-loose]')).toContainText('400'); // 家用沒有設預算，這張卡照發票寫 400
  await expect(page.locator('.budget-row').filter({ hasText: '審查餐飲' }).getByRole('progressbar')).toHaveAttribute('aria-valuetext', '已花 600，預算 5,000');
});

test('缺匯率的外幣帳戶：首頁不算進總資產，年度月表也不能當成 1 比 1', async ({ authedPage: page }) => {
  await newAccount(page, '薪轉戶', { initialBalance: 500 });
  await newAccount(page, '泰銖', { currency: 'THB', initialBalance: 1000 });
  const { netWorth } = await callApi<Home>(page, 'GET', '/api/home');
  expect(netWorth).toMatchObject({ total: 500, missingRates: ['THB'] });
  expect(await boardWorth(page)).toBe('500');
});

test('先記好下個月的支出時，年度月表寫「現在」的總資產要和首頁相同', async ({ authedPage: page }) => {
  const bank = await newAccount(page, '薪轉戶', { initialBalance: 5000 });
  await callApi(page, 'POST', '/api/transactions', { type: 'expense', date: nextMonth(), amount: 1200, currency: 'TWD', accountId: bank, categoryId: null, note: '保險' });
  const { netWorth } = await callApi<Home>(page, 'GET', '/api/home');
  expect(await boardWorth(page)).toBe(netWorth.total.toLocaleString('en-US'));
});

test('停止記帳的固定支出不會入帳，行事曆不能算進「接下來還有」', async ({ authedPage: page, testUser }) => {
  await page.clock.setFixedTime(new Date('2026-12-15T04:00:00Z'));
  // 分類已經刪掉，固定收支頁會說停止記帳。
  await query(`INSERT INTO recurring (id, user_id, type, amount, currency, fx_rate, category_id, account_id, frequency, start_date, note, is_active, last_generated, needs_attention, updated_at)
    VALUES ($1, $2, 'expense', 1200, 'TWD', '1', 'gone', '', 'monthly', '2026-11-28', '健身房', 1, '2026-11-28', 1, 1)`, [`${testUser.id}-r`, testUser.id]);
  await page.goto('/finance/recurring');
  await expect(page.locator('[data-recurring-trouble]')).toContainText('健身房');
  await page.goto('/finance/calendar');
  await expect(page.getByTestId('calendar-summary')).toContainText('本月');
  await expect(page.locator('[data-day="2026-12-28"]')).toBeVisible();
  await expect(page.getByTestId('calendar-summary')).not.toContainText('1,200');
});

test('還沒發放的股利不能算成「已領股利」，投資總覽要和股利頁相同', async ({ authedPage: page, testUser }) => {
  const stock = await createE2EStock(testUser.id, { symbol: '2330', name: '台積電', market: 'TW' }), account = await newAccount(page, '交割戶');
  await callApi(page, 'POST', '/api/stock-transactions', { stockId: stock.id, type: 'buy', date: '2026-01-05', shares: 100, price: 600, fee: 0 });
  await callApi(page, 'POST', '/api/stock-dividends', { stockId: stock.id, date: later(10), cashDividend: 500, stockDividendShares: 0, accountId: account });
  await page.goto('/stocks/dividends');
  await expect(page.getByTestId('dividend-received')).toHaveText('NT$0');
  await page.goto('/stocks/portfolio');
  const term = page.getByTestId('total-return').locator('div').filter({ hasText: '已領股利' });
  await expect(term).toContainText('已領股利');
  await expect(term.locator('dd')).toHaveText('0');
});

test('報表同樣寫「12 月花了」，按「本月」和從首頁點進來要是同一個數字', async ({ authedPage: page, testUser }) => {
  await page.clock.setFixedTime(new Date('2026-12-15T04:00:00Z'));
  await createE2ETransaction(testUser.id, { date: '2026-12-10', amount: 1000 });
  await createE2ETransaction(testUser.id, { date: '2026-12-28', amount: 300, note: '先記好的房租' });
  expect((await callApi<Home>(page, 'GET', '/api/home?yearMonth=2026-12')).expense).toBe(1300);
  const total = page.getByTestId('report-total'), title = page.getByRole('heading', { name: '12 月花了' });
  await page.goto('/finance/reports?period=custom&from=2026-12-01&to=2026-12-31'); // 首頁的「看報表」
  await expect(title).toBeVisible();
  await expect(total).toHaveText('NT$1,300');
  await page.goto('/finance/reports');
  await expect(total).toHaveText(/NT\$/);
  // 只算到今天也可以，但不能用同一個標題。
  if (await title.count()) await expect(total).toHaveText('NT$1,300');
});

// ── 存檔安全 ──

test('固定支出沒收到回應，改過金額再存：今天已經自動入帳的那筆也要是新的金額', async ({ authedPage: page }) => {
  const dialog = await newRule(page, '100', later());
  await page.route('**/api/recurring', async (route) => {
    if (route.request().method() !== 'POST') return route.fallback();
    await route.fetch(); // 伺服器已經存好
    await route.abort();
  });
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog.getByRole('alert')).toContainText('不確定有沒有存好');
  await dialog.getByRole('textbox', { name: '金額' }).fill('200');
  await dialog.getByRole('button', { name: '再試一次' }).click();
  await expect(dialog).toBeHidden();
  expect((await rules(page)).map(({ amount }) => amount)).toEqual([200]);
  expect(await booked(page)).toEqual([200]);
});

test('第一次在重試的那一刻才存好：固定支出只能有一筆，不能每個月扣兩次', async ({ authedPage: page }) => {
  const dialog = await newRule(page, '390', later(5));
  let first: string | null = null;
  await page.route('**/api/recurring', async (route) => {
    if (route.request().method() !== 'POST') return route.fallback();
    if (first === null) {
      first = route.request().postData();
      await route.fulfill({ status: 504, json: { error: 'gateway timeout' } }); // 中間的伺服器先放棄，後面的還在處理
      return;
    }
    await route.fetch({ postData: first });
    await route.continue();
  });
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog.getByRole('alert')).toContainText('不會存成兩筆');
  await dialog.getByRole('button', { name: '再試一次' }).click();
  await expect(dialog).toBeHidden();
  expect(await rules(page)).toHaveLength(1);
});

test('別處剛把固定支出改成 300，這裡只改名稱，不能把金額改回 100', async ({ authedPage: page }) => {
  const rule = { type: 'expense', amount: 100, currency: 'TWD', fxRate: 1, categoryId: null, accountId: null, frequency: 'monthly', startDate: later(20), note: '影音' };
  const { id } = await callApi<{ id: string }>(page, 'POST', '/api/recurring', rule);
  await page.goto('/finance/recurring');
  await page.getByRole('main').getByRole('listitem').filter({ hasText: '影音' }).getByRole('button').click();
  const dialog = page.getByRole('dialog');
  await dialog.getByRole('button', { name: '編輯' }).click();
  await dialog.getByLabel('名稱').fill('影音家庭版');
  await callApi(page, 'PUT', `/api/recurring/${id}`, { ...rule, amount: 300 });
  await dialog.getByRole('button', { name: '存好修改' }).click();
  await page.waitForTimeout(1500);
  expect((await rules(page))[0].amount).toBe(300);
});

test('只改貸款名稱，原本設定的帳戶不能不見', async ({ authedPage: page }) => {
  const accountId = await newAccount(page, '房貸戶');
  await callApi(page, 'POST', '/api/repayment-plans', { name: '房貸', principal: 1_000_000, annualRatePercent: 2, periods: 240, startDate: later(10), accountId });
  await page.goto('/finance/goals');
  await page.getByRole('button', { name: '編輯：房貸' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByLabel('名稱').fill('新家房貸');
  await dialog.getByRole('button', { name: '存好修改' }).click();
  await expect(page.getByRole('heading', { name: '新家房貸' })).toBeVisible();
  expect((await callApi<{ accountId: string | null }[]>(page, 'GET', '/api/repayment-plans'))[0].accountId).toBe(accountId);
});

/** 同一天買進再賣出的當沖，用證券帳戶。 */
async function dayTrade(page: Page, userId: string) {
  const stock = await createE2EStock(userId, { symbol: '2330', name: '台積電', market: 'TW' });
  const accountId = await newAccount(page, '證券戶', { category: 'securities' });
  const trade = { stockId: stock.id, date: '2026-12-01', shares: 1000, accountId };
  await callApi(page, 'POST', '/api/stock-transactions', { ...trade, type: 'buy', price: 600 });
  await callApi(page, 'POST', '/api/stock-transactions', { ...trade, type: 'sell', price: 610, dayTrade: true });
  return stock;
}
interface Trade { type: string; tax: number; day_trade: number; note: string; account_id: string | null }
const trades = (page: Page, stockId: string) => callApi<Trade[]>(page, 'GET', `/api/stock-transactions?stockId=${stockId}`);

test('讀不到帳戶時只改備註，不能把當沖取消、交易稅變兩倍', async ({ authedPage: page, testUser }) => {
  const stock = await dayTrade(page, testUser.id);
  const sold = async () => (await trades(page, stock.id)).find(({ type }) => type === 'sell')!;
  expect(await sold()).toMatchObject({ tax: 915, day_trade: 1 });
  await page.route('**/api/accounts', (route) => route.fulfill({ status: 500, json: { error: '伺服器忙碌' } }));
  await page.goto('/stocks/transactions');
  await page.locator('[data-trade]').filter({ hasText: '賣出 1,000 股' }).click();
  const dialog = page.getByRole('dialog', { name: '編輯賣出' });
  await expect(dialog.getByRole('alert').filter({ hasText: '要先讀到才能存' })).toBeVisible();
  if (!(await dialog.getByLabel('備註').isVisible())) await dialog.getByText('手續費、稅和備註').click();
  await dialog.getByLabel('備註').fill('第一次當沖');
  await dialog.getByRole('button', { name: '存好修改' }).click();
  await page.waitForTimeout(1500);
  expect(await sold()).toMatchObject({ tax: 915, day_trade: 1 });
});

test('讀不到帳戶時說不能存，就不能照樣存成沒有帳戶的買進', async ({ authedPage: page, testUser }) => {
  const stock = await createE2EStock(testUser.id, { symbol: '2330', name: '台積電', market: 'TW' });
  await newAccount(page, '證券戶', { category: 'securities' });
  await page.route('**/api/accounts', (route) => route.fulfill({ status: 500, json: { error: '伺服器忙碌' } }));
  await page.goto('/stocks/transactions');
  await page.getByRole('main').getByRole('button', { name: '記買進' }).first().click();
  const dialog = page.getByRole('dialog', { name: '記買進' });
  await dialog.getByLabel('股票', { exact: true }).selectOption(stock.id);
  await expect(dialog.getByRole('alert').filter({ hasText: '要先讀到才能存' })).toBeVisible();
  await dialog.getByLabel('股數').fill('1000');
  await dialog.getByLabel('每股價格').fill('600');
  await dialog.getByRole('button', { name: '存好' }).click();
  await page.waitForTimeout(1500);
  expect(await trades(page, stock.id)).toEqual([]);
});

// ── 共用外框 ──

test('鈴鐺正在讀的時候記了一筆，不能把之前的數字留五分鐘', async ({ authedPage: page }) => {
  let release = () => {}, asked = 0;
  const held = new Promise<void>((resolve) => { release = resolve; });
  await page.route((url) => url.pathname === '/api/home', async (route) => {
    const old = (asked += 1) === 1;
    const response = await route.fetch(), home = await response.json();
    if (old) await held; // 慢的網路：記一筆以前送出的，之後才回來
    await route.fulfill({ response, json: { ...home, todo: { ...home.todo, invoices: old ? 3 : 0, recurring: 0, shortfall: null } } });
  });
  await page.goto('/finance/goals');
  await expect.poll(() => asked).toBe(1);
  await openHere(page);
  await page.locator('#transaction-amount').fill('120');
  await pickAnyCategory(page.getByRole('dialog', { name: '記一筆' }));
  await saveButton(page.getByRole('dialog', { name: '記一筆' })).click();
  await expect(page.getByRole('dialog', { name: '記一筆' })).toBeHidden();
  await page.waitForTimeout(2500);
  release();
  await page.waitForTimeout(2500);
  await expect(page.getByRole('banner').getByRole('button', { name: /^待處理/ })).toHaveAccessibleName('待處理');
  await page.unrouteAll({ behavior: 'ignoreErrors' }); // 還在路上的請求不等了
});

test('檢視者的鈴鐺不能叫他去補固定收支的資料，他沒有權限改', async ({ authedPage: page }) => {
  await page.route('**/api/ledgers', async (route) => {
    const response = await route.fetch();
    await route.fulfill({ response, json: (await response.json()).map((ledger: object) => ({ ...ledger, role: 'viewer' })) });
  });
  await page.route((url) => url.pathname === '/api/home', async (route) => {
    const response = await route.fetch(), home = await response.json();
    await route.fulfill({ response, json: { ...home, todo: { ...home.todo, invoices: 0, recurring: 1, shortfall: null } } });
  });
  await page.goto('/finance/goals');
  await page.getByRole('banner').getByRole('button', { name: /^待處理/ }).click();
  const list = page.getByRole('dialog', { name: '待處理' });
  await expect(list).toContainText(/固定收支|沒有要處理的事/);
  await expect(list).not.toContainText('有資料要補');
});
