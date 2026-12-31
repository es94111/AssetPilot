// tests/e2e/unread-reference.test.ts — 帳戶讀不到時不能存、帳戶只讀一次、一千筆的清單
import type { Page } from '@playwright/test';
import { newAccount } from './support/accountPage';
import { callApi, importInvoice } from './support/api';
import { query } from './support/db';
import { expect, test } from './support/fixtures';
import { SUNDAY, candles, holding, portfolioOf } from './support/portfolio';
import { createE2EStock } from './support/testUser';
import { openHere, pickAnyCategory, saveButton } from './support/transactionForm';

test.use({ viewport: { width: 1440, height: 900 } });

/** 讓帳戶讀不到，回傳恢復的方法。 */
async function breakAccounts(page: Page) {
  let broken = true;
  await page.route((url) => url.pathname === '/api/accounts', (route) => (broken && route.request().method() === 'GET' ? route.fulfill({ status: 500, json: { error: '伺服器忙碌' } }) : route.fallback()));
  return () => { broken = false; };
}
/** 送出去的寫入。 */
function writesOf(page: Page, path: RegExp) {
  const writes: string[] = [];
  page.on('request', (request) => { if (request.method() !== 'GET' && path.test(request.url())) writes.push(`${request.method()} ${request.postData()}`); });
  return writes;
}
const blocked = '要先讀到才能存';

test('定期定額：讀不到帳戶時不能存；按存會再讀一次，讀到後帶好平常的帳戶', async ({ authedPage: page, testUser }) => {
  const stock = await createE2EStock(testUser.id, { symbol: '0050', name: '元大台灣50', market: 'TW' });
  const account = await newAccount(page, '證券戶', { category: 'securities' });
  await callApi(page, 'POST', '/api/stock-transactions', { stockId: stock.id, type: 'buy', date: '2026-01-05', shares: 10, price: 60, accountId: account });
  const fix = await breakAccounts(page), writes = writesOf(page, /stock-recurring/);
  await page.goto('/stocks/settings');
  await page.getByTestId('plans').getByRole('button', { name: '新增定期定額' }).click();
  const form = page.getByRole('dialog', { name: '新增定期定額' });
  await form.getByLabel('每次扣款').fill('5000');
  await expect(form.getByRole('alert').filter({ hasText: blocked })).toBeVisible();
  await form.getByRole('button', { name: '存好' }).click();
  await expect(form.getByRole('alert').filter({ hasText: blocked })).toHaveCount(2); // 上面一直都在，按鈕旁也說一次
  expect(writes).toEqual([]);

  fix();
  await form.getByRole('button', { name: '再試一次' }).click();
  await expect(form.getByRole('alert').filter({ hasText: blocked })).toHaveCount(0);
  await expect(form.getByLabel('每次扣款')).toHaveValue('5000');
  await expect(form.getByLabel(/帳戶/)).toHaveValue(account);
  await form.getByRole('button', { name: '存好' }).click();
  await expect(form).toHaveCount(0);
  expect((await callApi<{ accountId?: string; account_id?: string }[]>(page, 'GET', '/api/stock-recurring')).map((plan) => plan.accountId ?? plan.account_id)).toEqual([account]);
});

test('股利：讀不到帳戶時新增和修改都不能存，也不會怪使用者沒選帳戶', async ({ authedPage: page, testUser }) => {
  const stock = await createE2EStock(testUser.id, { symbol: '2330', name: '台積電', market: 'TW' });
  const account = await newAccount(page, '交割戶');
  await callApi(page, 'POST', '/api/stock-transactions', { stockId: stock.id, type: 'buy', date: '2026-01-05', shares: 100, price: 600 });
  await callApi(page, 'POST', '/api/stock-dividends', { stockId: stock.id, date: '2026-07-01', cashDividend: 500, stockDividendShares: 0, accountId: account });
  await breakAccounts(page);
  const writes = writesOf(page, /stock-dividends/);
  await page.goto('/stocks/dividends?year=2026');
  await page.locator('[data-dividend]').first().getByRole('button').click();
  const edit = page.getByRole('dialog', { name: '編輯股利' });
  await edit.getByLabel('備註').fill('第二季');
  await edit.getByRole('button', { name: '存好修改' }).click();
  await expect(edit.getByRole('alert').filter({ hasText: blocked }).first()).toBeVisible();
  await page.goto('/stocks/dividends?year=2026');
  await page.getByRole('main').getByRole('button', { name: '記股利' }).first().click();
  const add = page.getByRole('dialog', { name: '記股利' });
  await add.getByLabel(/^現金股利/).fill('800');
  await add.getByRole('button', { name: '存好' }).click();
  await expect(add.getByRole('alert').filter({ hasText: blocked }).first()).toBeVisible();
  await expect(add).not.toContainText('選一個帳戶。');
  expect(writes).toEqual([]);
});

test('目標：讀不到帳戶時不說「已刪除」，只改名稱會留著原本的帳戶', async ({ authedPage: page }) => {
  const account = await newAccount(page, '旅遊基金');
  await callApi(page, 'POST', '/api/goals', { name: '日本', targetAmount: 60_000, targetDate: '2027-12-31', accountId: account, categoryId: null });
  const fix = await breakAccounts(page);
  await page.goto('/finance/goals');
  await page.getByRole('button', { name: '編輯：日本' }).click();
  const form = page.getByRole('dialog');
  await expect(form.getByRole('alert')).toContainText('讀不到帳戶');
  await expect(form).not.toContainText('已刪除');
  await form.getByLabel('名稱').fill('日本賞楓');
  await form.getByRole('button', { name: '存好修改' }).click();
  await expect(page.getByRole('heading', { name: '日本賞楓' })).toBeVisible();
  expect((await callApi<{ accountId: string }[]>(page, 'GET', '/api/goals'))[0].accountId).toBe(account);

  await page.getByRole('button', { name: '編輯：日本賞楓' }).click();
  fix();
  await form.getByRole('button', { name: '再試一次' }).click();
  await expect(form.getByRole('alert')).toHaveCount(0);
  await expect(form.getByLabel('帳戶', { exact: true })).toHaveValue(account);
});

test('發票記成新的一筆：讀不到帳戶時不能存成沒有帳戶的支出', async ({ authedPage: page, testUser }) => {
  const account = await newAccount(page, '台新');
  const date = new Date(Date.now() - 86_400_000).toISOString().slice(0, 10);
  await callApi(page, 'POST', '/api/transactions', { type: 'expense', date, amount: 90, currency: 'TWD', accountId: account, categoryId: null, note: '全聯' });
  await importInvoice(testUser.id, { number: 'AB12345678', issueDate: date, seller: '全聯', total: 185, items: [{ name: '鮮乳', quantity: '1', unitPrice: '185', subtotal: '185' }] });
  const fix = await breakAccounts(page), writes = writesOf(page, /api\/transactions$/);
  await page.goto('/finance/invoices');
  await page.getByRole('button', { name: '開始確認' }).click();
  const panel = page.getByRole('complementary', { name: '確認發票' });
  await panel.getByRole('button', { name: '記成新的一筆' }).click();
  await expect(panel.getByRole('alert')).toContainText('現在還不能存');
  await expect(panel.getByLabel('帳戶')).toBeDisabled();
  await panel.getByRole('button', { name: '存好並綁定' }).click();
  await expect(panel.getByRole('alert')).toContainText('現在還不能存');
  expect(writes).toEqual([]);
  fix();
  await panel.getByRole('button', { name: '再試一次' }).click();
  await expect(panel.getByLabel('帳戶')).toHaveValue(account);
  await panel.getByRole('button', { name: '存好並綁定' }).click();
  await expect.poll(() => query('SELECT account_id FROM transactions WHERE user_id = $1 AND amount = 185', [testUser.id])).toEqual([{ account_id: account }]);
});

test('帳戶頁只讀一次帳戶；記一筆之後也只重讀一次', async ({ authedPage: page }) => {
  await newAccount(page, '薪轉戶');
  await page.goto('/finance/goals'); // 先選好帳本
  await expect.poll(() => page.evaluate(() => localStorage.getItem('assetpilot.active-ledger-id'))).toBeTruthy();
  const reads: string[] = [];
  page.on('request', (request) => { if (request.method() === 'GET' && new URL(request.url()).pathname === '/api/accounts') reads.push(request.url()); });
  await page.goto('/finance/accounts');
  await expect(page.locator('[data-account]').filter({ hasText: '薪轉戶' })).toBeVisible();
  await page.waitForTimeout(2500);
  expect(reads).toHaveLength(1);

  await openHere(page);
  const form = page.getByRole('dialog', { name: '記一筆' });
  await page.locator('#transaction-amount').fill('120');
  await pickAnyCategory(form);
  await page.waitForTimeout(2500);
  reads.length = 0;
  await saveButton(form).click();
  await expect(form).toBeHidden();
  await page.waitForTimeout(2500);
  expect(reads).toHaveLength(1);
});

test('一千筆買賣：按「全部」馬上有反應，最後整份都走得到', async ({ authedPage: page }, info) => {
  await page.clock.setFixedTime(SUNDAY);
  const trades = Array.from({ length: 1000 }, (_, i) => ({
    id: `t${i}`, stock_id: 'fake-2330', type: i % 3 === 2 ? 'sell' : 'buy', date: `20${17 + Math.floor(i / 112)}-0${1 + (Math.floor(i / 12) % 9)}-${10 + (i % 12)}`,
    shares: i % 3 === 2 ? 13 : 10, price: 600 + (i % 40), fee: 20, tax: i % 3 === 2 ? 18 : 0, day_trade: 0, account_id: null, note: '', created_at: i,
  }));
  await page.route((url) => url.pathname === '/api/stocks', (route) => route.fulfill({ json: portfolioOf([holding('2330', '台積電')]) }));
  await page.route(/\/api\/stock-(transactions|dividends)\?/, (route) => route.fulfill({ json: route.request().url().includes('transactions') ? trades : [] }));
  await page.route(/\/api\/stocks\/[^/]+\/history/, (route) => route.fulfill({ json: { transactions: [], candles: candles() } }));
  await page.goto('/stocks/portfolio?stock=fake-2330');
  const rows = page.locator('[data-record]'), toggle = page.getByRole('button', { name: /看全部 1,?000 筆/ });
  await expect(rows).toHaveCount(5);

  // 從按下去到畫面換好，以及之後補上其餘各批時，最久一次停住多久。
  const measured = await toggle.evaluate(async (button: HTMLElement) => {
    const waits: number[] = [];
    const frame = () => new Promise<void>((done) => { requestAnimationFrame(() => done()); });
    await frame();
    const started = performance.now();
    button.click();
    await frame(); await frame();
    const reply = performance.now() - started, shown = document.querySelectorAll('[data-record]').length;
    let last = performance.now();
    while (document.querySelectorAll('[data-record]').length < 1000 && last - started < 20_000) { await frame(); waits.push(performance.now() - last); last = performance.now(); }
    return { reply: Math.round(reply), shown, worst: Math.round(Math.max(0, ...waits)), all: Math.round(performance.now() - started) };
  });
  console.log('一千筆', JSON.stringify(measured));
  await info.attach('timing', { body: JSON.stringify(measured), contentType: 'application/json' });
  expect(measured.shown).toBeGreaterThanOrEqual(40);
  // 目標是 200 毫秒。測試機同時跑別的東西，留一倍的空間，以前要 1,400 毫秒。
  expect(measured.reply).toBeLessThan(400);
  expect(measured.worst).toBeLessThan(400);
  await expect(rows).toHaveCount(1000);

  // 焦點在新出現的第一筆，往下按得到下一筆；最後一筆也走得到。
  await expect(rows.nth(5).getByRole('button')).toBeFocused();
  await page.keyboard.press('Tab');
  await expect(rows.nth(6).getByRole('button')).toBeFocused();
  await rows.last().getByRole('button').focus();
  await expect(rows.last()).toBeInViewport();
  await expect(rows.last().getByRole('button')).toHaveAccessibleName(/買進 10 股/);
  await page.keyboard.press('Tab');
  await expect(page.getByRole('button', { name: '收起' })).toBeFocused();
});
