// tests/e2e/review69.test.ts — 審查 69 找到的問題，每個測試證明一個，修好以前會失敗
import type { BrowserContext, Page } from '@playwright/test';
import { callApi } from './support/api';
import { query } from './support/db';
import { expect, test } from './support/fixtures';
import { createE2ETransaction } from './support/testUser';
import { pickAnyCategory, pickType, saveButton } from './support/transactionForm';

const LIST = '/finance/transactions';
const form = (page: Page) => page.getByRole('dialog', { name: '記一筆' });
const amount = (page: Page) => page.locator('#transaction-amount');
const row = (page: Page, note: string) => page.locator('[data-tx]').filter({ hasText: note });

type Row = { id: string; type: string; amount: number; note: string };
const booked = async (page: Page) => (await callApi<{ data: Row[] }>(page, 'GET', '/api/transactions?limit=500')).data;
const amounts = async (page: Page) => (await booked(page)).map((item) => Number(item.amount)).sort((a, b) => a - b);
const today = () => new Date(Date.now() + 8 * 3_600_000).toISOString().slice(0, 10);

async function openForm(page: Page) {
  await expect(page.getByRole('combobox', { name: '目前帳本' })).toHaveValue(/.+/);
  await page.keyboard.press('Alt+n');
  await expect(form(page)).toBeVisible();
  await expect(page.getByRole('group', { name: '建議' }).getByRole('button').first()).toBeVisible();
}

/** 像另一台裝置一樣直接改伺服器上的那一筆。 */
async function changeElsewhere(context: BrowserContext, id: string, change: object) {
  const { origin } = new URL(process.env.E2E_BASE_URL!);
  const old = await (await context.request.get(`/api/transactions/${id}`)).json();
  const reply = await context.request.put(`/api/transactions/${id}`, {
    headers: { Origin: origin },
    data: { type: old.type, date: old.date, amount: old.amount, currency: 'TWD', categoryId: old.categoryId ?? null, accountId: old.accountId ?? null, note: old.note, ...change },
  });
  expect(reply.ok(), await reply.text()).toBeTruthy();
}

test('沒收到回應後改成轉帳，第二次也等不到回應，開新分頁接續再存，只能有一組轉帳', async ({ authedPage: page }) => {
  const account = async (name: string) => (await callApi<{ id: string }>(page, 'POST', '/api/accounts', { name, category: 'bank', currency: 'TWD', initialBalance: 0 })).id;
  const [from, to] = [await account('甲'), await account('乙')];
  await page.route('**/api/transactions', async (route) => {
    if (route.request().method() !== 'POST') return route.fallback();
    await route.fetch(); // 伺服器有收到支出
    await route.fulfill({ status: 504, json: { error: 'gateway timeout' } });
  }, { times: 1 });
  let transferBooked = () => {};
  const recorded = new Promise<void>((resolve) => { transferBooked = resolve; });
  await page.route('**/api/transactions/transfer', async (route) => {
    await route.fetch(); // 伺服器也記好了轉帳，但一直沒有回應
    transferBooked();
  }, { times: 1 });

  await page.goto('/dashboard');
  await openForm(page);
  await amount(page).fill('120');
  await pickAnyCategory(form(page));
  await saveButton(form(page)).click();
  await expect(form(page).getByText('gateway timeout')).toBeVisible();
  await pickType(form(page), '轉帳');
  await page.locator('#transaction-from').selectOption(from);
  await page.locator('#transaction-to').selectOption(to);
  await saveButton(form(page)).click();
  await recorded;
  expect((await booked(page)).map(({ type }) => type).sort()).toEqual(['transfer_in', 'transfer_out']);

  // 一直轉圈，開新分頁接續同一筆。分頁當掉或被系統收走再打開也一樣。
  const next = await page.context().newPage();
  await next.goto('/dashboard');
  await openForm(next);
  await form(next).getByRole('button', { name: '接續' }).click();
  await expect(next.locator('#transaction-to')).toHaveValue(to);
  await saveButton(form(next)).click();
  await expect(form(next)).toBeHidden();
  expect((await booked(next)).map(({ type }) => type).sort()).toEqual(['transfer_in', 'transfer_out']);
});

test('別台裝置剛改過金額，這裡只改備註，不能把金額改回舊的', async ({ authedPage: page, testUser }) => {
  const id = await createE2ETransaction(testUser.id, { type: 'expense', amount: 100, date: today(), note: '午餐' });
  await page.goto(LIST);
  await row(page, '午餐').click();
  await page.getByRole('button', { name: '編輯這筆' }).click();
  const dialog = page.getByRole('dialog', { name: '編輯交易' });
  await expect(amount(page)).toHaveValue('100');
  await changeElsewhere(page.context(), id, { amount: 300 });
  await page.locator('#transaction-note').fill('午餐便當');
  await saveButton(dialog).click();
  await expect.poll(async () => (await dialog.isHidden()) || (await dialog.getByRole('alert').count()) > 0).toBe(true);
  expect(await amounts(page)).toEqual([300]);
});

test('按「選取全部」後馬上換篩選，不能留下看不見的選取', async ({ authedPage: page, testUser }) => {
  for (let index = 0; index < 51; index += 1) await createE2ETransaction(testUser.id, { type: 'expense', amount: 10, date: today(), note: `早餐 ${index}` });
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 999, date: today(), note: '房租' });
  let release = () => {};
  const held = new Promise<void>((resolve) => { release = resolve; });
  await page.goto(LIST);
  await expect(page.locator('[data-tx]')).toHaveCount(50);
  await page.getByRole('checkbox', { name: '選取目前看得到的交易' }).or(page.locator('thead input[type=checkbox]')).first().click();
  await page.route((url) => url.pathname === '/api/transactions' && url.searchParams.get('limit') === '500', async (route) => { await held; await route.continue(); });
  await page.getByRole('button', { name: /選取全部/ }).click();
  await page.locator('#transaction-search').fill('房租');
  await expect(page.locator('[data-tx]')).toHaveCount(1);
  await expect(page.locator('.tx-bar')).toHaveCount(0);
  const answered = page.waitForResponse((response) => new URL(response.url()).searchParams.get('limit') === '500');
  release();
  await answered;
  await page.waitForTimeout(300);
  await expect(page.locator('.tx-bar')).toHaveCount(0);
});

test('回應是 200 但不是 JSON 時，伺服器沒記，不能說已經記好', async ({ authedPage: page }) => {
  await page.route('**/api/transactions', (route) => (route.request().method() === 'POST'
    ? route.fulfill({ status: 200, contentType: 'text/html', body: '<html>請先登入無線網路</html>' }) : route.fallback()));
  await page.goto('/dashboard');
  await openForm(page);
  await amount(page).fill('120');
  await pickAnyCategory(form(page));
  await saveButton(form(page)).click();
  await page.waitForTimeout(1500);
  expect(await amounts(page)).toEqual([]);
  await expect(page.getByRole('status').filter({ hasText: /已記/ })).toHaveCount(0);
  await expect(form(page)).toBeVisible();
});

test('兩個分頁接續同一筆，後存的改過金額，不能說已記 200 但帳上沒有', async ({ authedPage: page }) => {
  await page.goto('/dashboard');
  await openForm(page);
  await amount(page).fill('120');
  await pickAnyCategory(form(page));
  await page.keyboard.press('Escape');
  await expect(form(page)).toBeHidden();
  const other = await page.context().newPage();
  await other.goto('/dashboard');
  for (const tab of [page, other]) {
    await openForm(tab);
    await form(tab).getByRole('button', { name: '接續' }).click();
    await expect(amount(tab)).toHaveValue('120');
  }
  await saveButton(form(page)).click();
  await expect(form(page)).toBeHidden();
  await amount(other).fill('200');
  await saveButton(form(other)).click();
  await expect(other.getByRole('status').filter({ hasText: /已記 .+ 200/ })).toBeVisible();
  expect(await amounts(page)).toContain(200);
});

test('儲存還沒回應時改了金額，帳上要和畫面最後的金額相同', async ({ authedPage: page }) => {
  let release = () => {};
  const held = new Promise<void>((resolve) => { release = resolve; });
  await page.route('**/api/transactions', async (route) => {
    if (route.request().method() === 'POST') await held;
    await route.continue();
  });
  await page.goto('/dashboard');
  await openForm(page);
  await amount(page).fill('120');
  await pickAnyCategory(form(page));
  await saveButton(form(page)).click();
  // 鎖住欄位也可以，那畫面最後的金額就是 120。
  await amount(page).fill('150', { timeout: 1000 }).catch(() => {});
  const last = Number(await amount(page).inputValue());
  release();
  await expect.poll(() => amounts(page)).toHaveLength(1);
  await page.waitForTimeout(500);
  expect(await amounts(page)).toEqual([last]);
});

test('修改沒收到回應就放棄，清單要重新讀取，不能留著舊的金額', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 100, date: today(), note: '午餐' });
  await page.route('**/api/transactions/*', async (route) => {
    if (route.request().method() !== 'PUT') return route.fallback();
    await route.fetch(); // 伺服器已經改好
    await route.fulfill({ status: 504, json: { error: 'gateway timeout' } });
  });
  await page.goto(LIST);
  await row(page, '午餐').click();
  await page.getByRole('button', { name: '編輯這筆' }).click();
  const dialog = page.getByRole('dialog', { name: '編輯交易' });
  await amount(page).fill('300');
  await saveButton(dialog).click();
  await expect(dialog.getByText('gateway timeout')).toBeVisible();
  await page.keyboard.press('Escape');
  await page.getByRole('button', { name: '放棄' }).click();
  await expect(dialog).toBeHidden();
  expect(await amounts(page)).toEqual([300]);
  await expect(row(page, '午餐')).toContainText('300', { timeout: 3000 });
});

test('讀不到帳戶與分類時，不能悄悄存成沒有帳戶也沒有分類', async ({ authedPage: page }) => {
  await page.route('**/api/accounts', (route) => route.fulfill({ status: 500, json: { error: '伺服器忙碌' } }));
  await page.goto('/dashboard');
  await expect(page.getByRole('combobox', { name: '目前帳本' })).toHaveValue(/.+/);
  await page.keyboard.press('Alt+n');
  await expect(form(page).getByRole('button', { name: '再試一次' }).or(form(page).getByText('重試')).first()).toBeVisible();
  await amount(page).fill('77');
  await saveButton(form(page)).click();
  await page.waitForTimeout(1500);
  expect(await amounts(page)).toEqual([]);
  await expect(form(page)).toBeVisible();
});

test('選取的交易在別處刪掉後，清單更新時要一起移出選取，其他的仍然能刪', async ({ authedPage: page, testUser }) => {
  const gone = await createE2ETransaction(testUser.id, { type: 'expense', amount: 10, date: today(), note: '早餐' });
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 20, date: today(), note: '午餐' });
  await page.goto(LIST);
  await expect(page.locator('[data-tx]')).toHaveCount(2);
  await page.locator('thead input[type=checkbox]').click();
  await expect(page.locator('.tx-bar')).toContainText('已選 2 筆');
  await query('DELETE FROM transactions WHERE id = $1', [gone]); // 別台裝置刪掉
  await page.evaluate(() => window.dispatchEvent(new CustomEvent('assetpilot:data-changed', { detail: { scope: 'transactions' } })));
  await expect(page.locator('[data-tx]')).toHaveCount(1);
  await expect(page.locator('.tx-bar')).toContainText('已選 1 筆', { timeout: 3000 });
});

test('存好後表單正在關閉時馬上再記一筆，第二筆也要記到帳上', async ({ authedPage: page }) => {
  await page.goto(LIST);
  await openForm(page);
  await amount(page).fill('120');
  await pickAnyCategory(form(page));
  // 關閉動畫一開始就按頂欄的「記一筆」，和手快的人一樣。動畫跑完以前按都會發生。
  await page.evaluate(() => {
    const popup = document.querySelector('[data-slot="dialog-content"]')!;
    new MutationObserver((_, observer) => {
      if (!popup.hasAttribute('data-closed')) return;
      observer.disconnect();
      setTimeout(() => document.querySelector<HTMLElement>('.shell-add')!.click(), 60);
    }).observe(popup, { attributes: true });
  });
  await saveButton(form(page)).click();
  await expect.poll(() => amounts(page)).toEqual([120]);
  await page.waitForTimeout(500);
  await expect(form(page)).toBeVisible();
  await amount(page).fill('50');
  if (!(await page.locator('#transaction-category').getAttribute('data-value'))) await pickAnyCategory(form(page));
  await saveButton(form(page)).click();
  await expect(page.getByRole('status').filter({ hasText: /已記 .+ 50/ })).toBeVisible();
  expect(await amounts(page)).toEqual([50, 120]);
});
