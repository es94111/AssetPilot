// tests/e2e/invoices.test.ts — 發票頁：一張一個決定
import type { Page } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { callApi, createSharedLedger, importInvoice } from './support/api';
import { query } from './support/db';
import { test, expect } from './support/fixtures';
import { createE2ETransaction } from './support/testUser';
import { forceTheme } from './support/theme';

const day = (back: number) => new Date(Date.now() + 8 * 3_600_000 - back * 86_400_000).toISOString().slice(0, 10);
const linkOf = async (id: string) => (await query<{ transaction_id: string | null }>('SELECT transaction_id FROM expense_invoices WHERE id = $1', [id]))[0].transaction_id;
const milk = [{ name: '鮮乳', quantity: '1', unitPrice: '185', subtotal: '185' }];

/** 另外多放幾張，只有清單需要的欄位。 */
async function more(userId: string, count: number, start = 3) {
  await query(`INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, details_discount_total, allocation_method)
    SELECT $1 || '-more-' || n, $1, 'CD' || (10000000 + n), d, d || 'T13:00:00+08:00', '11512', '店家' || n, '', 1000 + n, '0', 'proportional'
    FROM (SELECT n, to_char(now() - (n + $3::int) * interval '1 day', 'YYYY-MM-DD') AS d FROM generate_series(1, $2::int) n) s`, [userId, count, start]);
}
const panel = (page: Page) => page.getByRole('complementary', { name: '確認發票' });

test('帳本清單比較慢時，剛打的搜尋字不會不見，發票也只讀一次', async ({ authedPage: page, testUser }) => {
  await more(testUser.id, 2);
  let go = () => {};
  const held = new Promise<void>((done) => { go = done; });
  const asked: string[] = [];
  page.on('request', (request) => { const url = new URL(request.url()); if (url.pathname === '/api/invoices') asked.push(url.search); });
  await page.route((url) => url.pathname === '/api/ledgers', async (route) => { await held; await route.fallback(); });
  await page.goto('/finance/invoices');
  // 還不知道是哪一本帳，先不畫等一下會整頁重來的畫面。
  await expect(page.getByRole('main').getByRole('status')).toBeVisible();
  expect(asked).toEqual([]);
  go();
  const search = page.getByRole('main').getByRole('searchbox');
  await search.fill('店家2');
  await expect(page.getByRole('combobox', { name: '目前帳本' })).toHaveValue(/.+/);
  await page.waitForLoadState('networkidle');
  await expect(search).toHaveValue('店家2');
  expect(asked).toEqual([...new Set(asked)]);
});

test('數量和首頁、鈴鐺一致，最像的一筆先提出理由，綁好接著看下一張，可以復原', async ({ authedPage: page, testUser }) => {
  // 兩筆同一天同金額，伺服器不會自己綁，由人決定。
  const wanted = await createE2ETransaction(testUser.id, { amount: 185, date: day(1), note: '全聯' });
  await createE2ETransaction(testUser.id, { amount: 185, date: day(1), note: '晚餐' });
  const invoice = await importInvoice(testUser.id, { number: 'AB12345678', issueDate: day(1), seller: '全聯實業股份有限公司', total: 185, items: milk });
  await more(testUser.id, 2);
  await page.goto('/finance/invoices');
  await expect(page.getByRole('heading', { name: '3 張發票待確認' })).toBeVisible();
  expect((await callApi<{ todo: { invoices: number } }>(page, 'GET', '/api/home')).todo.invoices).toBe(3);

  await page.getByRole('button', { name: '開始確認' }).click();
  const best = panel(page).getByRole('listitem').filter({ hasText: '最可能是這一筆' });
  await expect(best).toContainText('全聯');
  await expect(best).toContainText('同一天、金額一樣、店名相同');
  await best.getByRole('button', { name: '綁到這一筆' }).click();
  await expect(page.getByRole('heading', { name: '2 張發票待確認' })).toBeVisible();
  await expect(panel(page).getByRole('heading', { name: '店家1' })).toBeVisible();
  expect(await linkOf(invoice)).toBe(wanted);

  await page.getByRole('button', { name: '復原' }).click();
  await expect(page.getByRole('heading', { name: '3 張發票待確認' })).toBeVisible();
  expect(await linkOf(invoice)).toBeNull();
});

test('記成新的一筆：回應遺失後再按一次，不會記成兩筆', async ({ authedPage: page, testUser }) => {
  const invoice = await importInvoice(testUser.id, { number: 'AB12345678', issueDate: day(1), seller: '全聯', total: 185, items: milk });
  await page.goto('/finance/invoices');
  await page.getByRole('button', { name: '開始確認' }).click();
  await panel(page).getByRole('button', { name: '記成新的一筆' }).click();
  let lost = false;
  await page.route('**/api/transactions', async (route) => {
    if (route.request().method() !== 'POST' || lost) return route.fallback();
    lost = true;
    await route.fetch();
    return route.abort('connectionreset');
  });
  await panel(page).getByRole('button', { name: '存好並綁定' }).click();
  await expect(panel(page).getByRole('alert')).toContainText('不確定有沒有記好');
  await expect(panel(page).getByLabel('備註')).toHaveValue('全聯');
  await panel(page).getByRole('button', { name: '存好並綁定' }).click();
  await expect(page.getByRole('heading', { name: '發票都對好了' })).toBeVisible();
  expect(await linkOf(invoice)).not.toBeNull();
  expect(await query('SELECT id FROM transactions WHERE user_id = $1', [testUser.id])).toHaveLength(1);
});

test('在「全部」記成新的一筆再復原，明細不會還寫著已經綁定', async ({ authedPage: page, testUser }) => {
  const invoice = await importInvoice(testUser.id, { number: 'AB12345678', issueDate: day(1), seller: '全聯', total: 185, items: milk });
  await page.goto('/finance/invoices');
  await page.locator('label').filter({ hasText: /^全部/ }).click();
  await page.getByRole('button', { name: /全聯/ }).click();
  await panel(page).getByRole('button', { name: '記成新的一筆' }).click();
  await panel(page).getByRole('button', { name: '存好並綁定' }).click();
  await expect(page.getByRole('button', { name: '解除綁定' })).toBeVisible();
  await page.getByRole('button', { name: '復原' }).click();
  await expect(panel(page).getByRole('button', { name: '記成新的一筆' })).toBeVisible();
  await expect(page.getByRole('button', { name: '解除綁定' })).toHaveCount(0);
  expect(await linkOf(invoice)).toBeNull();
});

test('不處理的可以找回來，重新整理後還在', async ({ authedPage: page, testUser }) => {
  await importInvoice(testUser.id, { number: 'AB12345678', issueDate: day(1), seller: '停車場', total: 40, items: [] });
  await page.goto('/finance/invoices');
  await page.getByRole('button', { name: '開始確認' }).click();
  await panel(page).getByRole('button', { name: '不處理' }).click();
  await expect(page.getByText('另外 1 張放在「不處理」', { exact: false })).toBeVisible();
  await expect(page.getByRole('heading', { name: '發票都對好了' })).toBeVisible();
  const pending = async () => (await callApi<{ todo: { invoices: number } }>(page, 'GET', '/api/home')).todo.invoices;
  expect(await pending()).toBe(0);
  await page.evaluate(() => Object.keys(localStorage).filter((key) => key.includes('invoices-skipped')).forEach((key) => localStorage.removeItem(key)));
  await page.reload();
  await page.locator('label').filter({ hasText: /^不處理/ }).click();
  await page.getByRole('button', { name: /停車場/ }).click();
  await page.getByRole('button', { name: '放回待確認' }).click();
  await expect(page.getByText('放在「不處理」', { exact: false })).toHaveCount(0);
  await expect(page.getByRole('heading', { name: '1 張發票待確認' })).toBeVisible();
  expect(await pending()).toBe(1);
});

test('以前記在這台裝置的「不處理」會搬到伺服器，沒搬成功的下次再搬', async ({ authedPage: page, testUser }) => {
  await more(testUser.id, 3);
  await page.goto('/finance/invoices');
  await expect(page.getByRole('heading', { name: '3 張發票待確認' })).toBeVisible();
  const key = await page.evaluate((ids) => {
    const name = `assetpilot.invoices-skipped:${localStorage.getItem('assetpilot.active-ledger-id')}`;
    localStorage.setItem(name, JSON.stringify(ids));
    return name;
  }, [`${testUser.id}-more-1`, 'gone', `${testUser.id}-more-2`]);
  let failing = true;
  await page.route('**/api/invoices/*-more-2', (route) => (failing && route.request().method() === 'PATCH' ? route.fulfill({ status: 503, json: {} }) : route.continue()));
  await page.reload();
  await expect(page.getByRole('heading', { name: '2 張發票待確認' })).toBeVisible();
  expect(await page.evaluate((name) => JSON.parse(localStorage.getItem(name) ?? '[]').length, key)).toBe(1);
  failing = false;
  await page.reload();
  await expect(page.getByRole('heading', { name: '1 張發票待確認' })).toBeVisible();
  await expect.poll(() => page.evaluate((name) => localStorage.getItem(name), key)).toBeNull();
  expect(await query('SELECT id FROM expense_invoices WHERE user_id = $1 AND bound_amount = 0', [testUser.id])).toHaveLength(2);
});

test('三百張發票：數量是全部的，先列五十張，用搜尋找得到最舊的', async ({ authedPage: page, testUser }) => {
  await more(testUser.id, 300);
  await page.goto('/finance/invoices');
  await expect(page.getByRole('heading', { name: '300 張發票待確認' })).toBeVisible();
  await expect(page.locator('[data-invoice]')).toHaveCount(50);
  await page.getByRole('button', { name: '再看 50 張' }).click();
  await expect(page.locator('[data-invoice]')).toHaveCount(100);
  await page.getByRole('searchbox', { name: '搜尋店名、號碼、金額' }).fill('1,300');
  await expect(page.locator('[data-invoice]')).toHaveCount(1);
  await expect(page.getByRole('button', { name: /店家300/ })).toBeVisible();
});

test('「已綁定」換到「全部」時，沒綁定的也在，數量跟著變', async ({ authedPage: page, testUser }) => {
  const tx = await createE2ETransaction(testUser.id, { amount: 185, date: day(1), note: '全聯' });
  const invoice = await importInvoice(testUser.id, { number: 'AB12345678', issueDate: day(1), seller: '全聯', total: 185, items: milk });
  await query('UPDATE expense_invoices SET transaction_id = $2 WHERE id = $1', [invoice, tx]);
  await more(testUser.id, 2);
  await page.goto('/finance/invoices');
  const tab = (name: RegExp) => page.locator('label').filter({ hasText: name }).click();
  await tab(/^已綁定/);
  await expect(page.getByRole('button', { name: /全聯/ })).toBeVisible();
  await expect(page.getByRole('button', { name: /店家/ })).toHaveCount(0);
  await tab(/^全部/);
  await expect(page.getByRole('button', { name: /店家/ })).toHaveCount(2);
  await tab(/^已綁定/);
  await expect(page.getByRole('button', { name: /店家/ })).toHaveCount(0);
  await expect(page.getByRole('button', { name: /全聯/ })).toBeVisible();
});

test('綁定的支出改過金額後，內容沒有改也能重新確認分攤', async ({ authedPage: page, testUser }) => {
  const tx = await createE2ETransaction(testUser.id, { amount: 185, date: day(1), note: '全聯' });
  const invoice = await importInvoice(testUser.id, { number: 'AB12345678', issueDate: day(1), seller: '全聯', total: 185, items: milk });
  await callApi(page, 'PATCH', `/api/invoices/${invoice}`, { transactionId: tx });
  await query('UPDATE transactions SET amount = 170, original_amount = 170, twd_amount = 170 WHERE id = $1', [tx]);
  await page.goto('/finance/invoices');
  await page.locator('label').filter({ hasText: /^已綁定/ }).click();
  await page.getByRole('button', { name: /全聯/ }).click();
  const detail = page.getByRole('complementary', { name: '發票明細' });
  await detail.getByText('付款與品項分類', { exact: true }).click();
  await expect(detail.getByText('請確認各品項實付')).toBeVisible();
  const save = detail.getByRole('button', { name: '存好修改' });
  await save.click();
  await expect(page.getByText('付款與品項分類已存好')).toBeVisible();
  await expect(detail.getByText('請確認各品項實付')).toHaveCount(0);
  await expect(save).toBeDisabled();
  expect((await callApi<{ allocationStatus: string }>(page, 'GET', `/api/invoices/${invoice}`)).allocationStatus).toBe('ready');
});

test('發票存摺連不上時說沒有更新、沒有存好；沒收到回應才說不確定', async ({ authedPage: page }) => {
  const settings = { configured: true, connected: true, allocationMethod: 'proportional' };
  const refusal = { status: 502, json: { error: '目前無法連線到發票存摺，請稍後再試', code: 'InvoiceProviderUnavailable' } };
  let down = true;
  await page.route('**/api/invoices/settings', (route) => (route.request().method() === 'GET' ? route.fulfill({ json: settings }) : route.fulfill(refusal)));
  await page.route('**/api/invoices/sync', (route) => (down ? route.fulfill(refusal) : route.fulfill({ status: 502, body: '<html></html>' })));
  await page.goto('/finance/invoices');
  await page.getByRole('button', { name: '更新發票' }).click();
  await expect(page.getByText('的發票沒有更新')).toBeVisible();
  await expect(page.getByText('目前無法連線到發票存摺')).toBeVisible();
  down = false;
  await page.getByRole('button', { name: '更新發票' }).click();
  await expect(page.getByText('不確定有沒有更新完')).toBeVisible();

  await page.getByRole('button', { name: '發票設定' }).click();
  await page.getByLabel('發票存摺唯讀金鑰').fill('inv_test');
  await page.getByRole('button', { name: '存好設定' }).click();
  await expect(page.getByRole('dialog').getByRole('alert')).toContainText('目前無法連線到發票存摺');
});

test('共用帳本說明發票只在個人帳本，讀取失敗可以再試', async ({ authedPage: page }) => {
  const ledger = await createSharedLedger(page, '家用');
  await page.goto('/finance/invoices');
  await page.evaluate((id) => localStorage.setItem('assetpilot.active-ledger-id', id), ledger.id);
  await page.reload();
  await expect(page.getByText('發票只在個人帳本')).toBeVisible();
  let failing = true;
  await page.route('**/api/invoices?*', (route) => (failing ? route.fulfill({ status: 500, json: {} }) : route.continue()));
  // 換帳本會重新載入。新的頁面在帳本清單回來以前先讀一次發票，清單到了整塊換掉再讀一次，
  // 所以要等到清單回來，不然按到的「再試一次」馬上就不見了。
  const reloaded = page.waitForEvent('load');
  await page.getByRole('button', { name: '切換到個人帳本' }).click();
  await reloaded;
  await expect(page.getByRole('combobox', { name: '目前帳本', exact: true })).toHaveValue(/^personal:/);
  await expect(page.getByRole('button', { name: '再試一次' })).toBeVisible();
  failing = false;
  await page.getByRole('button', { name: '再試一次' }).click();
  await expect(page.getByText('還沒有發票').first()).toBeVisible();
});

for (const theme of ['light', 'dark'] as const) {
  test(`發票頁沒有重大無障礙問題，隱藏金額時不會外洩（${theme}）`, async ({ authedPage: page, testUser }, info) => {
    await createE2ETransaction(testUser.id, { amount: 7180, date: day(1), note: '全聯' });
    await importInvoice(testUser.id, { number: 'AB12345678', issueDate: day(1), seller: '全聯', total: 7185, items: [] });
    await forceTheme(page, theme);
    await page.goto('/finance/invoices');
    await page.getByRole('button', { name: '開始確認' }).click();
    await expect(panel(page).getByText('同一天、少 5', { exact: false })).toBeVisible();
    await assertNoSeriousA11yViolations(page, info, `invoices-${theme}`);
    await page.getByRole('button', { name: '隱藏金額' }).click();
    await expect(panel(page).getByText('•••••').first()).toBeVisible();
    await expect(page.locator('#main-content')).not.toContainText('7,18');
    expect(await page.locator('#main-content').innerHTML()).not.toMatch(/7,?18[05]/);
  });
}
