// tests/e2e/budget.test.ts — 預算（issue #264）
import type { Page } from '@playwright/test';
import { callApi } from './support/api';
import { test, expect } from './support/fixtures';
import { createE2EExpenseCategory, createE2ETransaction } from './support/testUser';

const hero = (page: Page) => page.locator('[data-budget-hero]');
const bar = (page: Page) => hero(page).getByRole('progressbar', { name: '總預算' });

test('user can create and edit a monthly budget end-to-end', async ({ authedPage }) => {
  await authedPage.goto('/finance/budget');
  await expect(authedPage.getByRole('heading', { name: '規劃', level: 1 })).toBeVisible();

  await authedPage.getByRole('button', { name: '設定預算' }).click();

  const dialog = authedPage.getByRole('dialog');
  await expect(dialog.getByText('第 1 步，共 3 步：選方式')).toBeVisible();
  await dialog.getByRole('radio', { name: /^自己填/ }).check();
  await dialog.getByRole('button', { name: '下一步' }).click();
  await dialog.getByLabel('總預算').fill('5000');
  await dialog.getByRole('button', { name: '下一步' }).click();
  await dialog.getByRole('button', { name: '存好' }).click();

  await expect(dialog).toBeHidden();
  await expect(bar(authedPage)).toHaveAttribute('aria-valuetext', '已花 0，預算 5,000');
  await expect(hero(authedPage)).toContainText('5,000');

  await authedPage.getByRole('button', { name: '調整預算' }).click();
  await dialog.getByLabel('總預算').fill('6000');
  await dialog.getByRole('button', { name: '存好修改' }).click();
  await expect(dialog).toBeHidden();
  await expect(bar(authedPage)).toHaveAttribute('aria-valuetext', '已花 0，預算 6,000');
});

test('月底午夜前打開編輯，午夜後儲存，預算仍留在原本的月份', async ({ authedPage: page, baseURL }) => {
  const created = await page.request.post('/api/budgets', {
    headers: { Origin: new URL(baseURL!).origin }, data: { categoryId: null, amount: 5000, yearMonth: '2026-12' },
  });
  expect(created.ok(), await created.text()).toBeTruthy();

  await page.clock.setFixedTime(new Date('2026-12-31T15:59:00Z')); // 臺北 23:59
  await page.goto('/finance/budget');
  await expect(page.getByText('2026 年 12 月')).toBeVisible();
  await page.getByRole('button', { name: '調整預算' }).click();
  const dialog = page.getByRole('dialog');
  await page.clock.setFixedTime(new Date('2026-12-31T16:01:00Z')); // 臺北 1 月 1 日 00:01
  await dialog.getByLabel('總預算').fill('6000');
  await dialog.getByRole('button', { name: '存好修改' }).click();
  await expect(dialog).toBeHidden();

  const amounts = async (month: string) => {
    const data = await (await page.request.get(`/api/budgets?yearMonth=${month}`)).json();
    return (data.budgets ?? data).map((budget: { amount: number }) => Number(budget.amount));
  };
  expect({ december: await amounts('2026-12'), january: await amounts('2027-01') }).toEqual({ december: [6000], january: [] });
});

test('非臺灣時區：先送出的臺灣月份比較晚回來時，不能蓋掉帳本這個月的預算', async ({ authedPage: page, baseURL }) => {
  for (const [yearMonth, amount] of [['2026-12', 1212], ['2027-01', 101]]) {
    const created = await page.request.post('/api/budgets', {
      headers: { Origin: new URL(baseURL!).origin }, data: { categoryId: null, amount, yearMonth },
    });
    expect(created.ok(), await created.text()).toBeTruthy();
  }
  await page.route('**/api/ledgers', async (route) => {
    const response = await route.fetch();
    const rows = await response.json();
    await route.fulfill({ response, json: rows.map((row: object) => ({ ...row, timezone: 'America/New_York' })) });
  });
  await page.route('**/api/budgets?yearMonth=2027-01', async (route) => {
    await new Promise((resolve) => setTimeout(resolve, 2500));
    await route.continue();
  });
  const late = page.waitForEvent('requestfinished', (request) => request.url().endsWith('/api/budgets?yearMonth=2027-01'));
  await page.clock.setFixedTime(new Date('2026-12-31T23:30:00Z')); // 紐約 12 月 31 日，臺北 1 月 1 日
  await page.goto('/finance/budget');
  await expect(page.getByText('2026 年 12 月')).toBeVisible();
  await expect(bar(page)).toHaveAttribute('aria-valuetext', '已花 0，預算 1,212'); // 先看到正確的
  await late;
  await page.waitForTimeout(500);
  await expect(bar(page), '標題是 12 月，內容變成 1 月的預算').toHaveAttribute('aria-valuetext', '已花 0，預算 1,212');
});

interface Saved { id: string; categoryId: string | null; amount: number }
const budgets = (page: Page, month: string) => callApi<Saved[]>(page, 'GET', `/api/budgets?yearMonth=${month}`);
const child = (parentId: string, name: string) => ({ name, type: 'expense', color: '#6c5ce7', parentId });

test('預算頁的還能花和首頁相同，父分類不重複加上子分類', async ({ authedPage: page, testUser }) => {
  await page.clock.setFixedTime(new Date('2026-12-15T04:00:00Z'));
  const food = await createE2EExpenseCategory(testUser.id, '吃飯');
  const { id: drink } = await callApi<{ id: string }>(page, 'POST', '/api/categories', child(food, '飲料'));
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 700, date: '2026-12-10', categoryId: drink });
  for (const [categoryId, amount] of [[null, 10000], [food, 3000], [drink, 500]] as const) await callApi(page, 'POST', '/api/budgets', { categoryId, amount, yearMonth: '2026-12' });

  await page.goto('/dashboard?month=2026-12');
  await expect(page.getByRole('main')).toContainText('9,300');
  await page.goto('/finance/budget');
  await expect(hero(page)).toContainText('12 月還能花');
  await expect(hero(page)).toContainText('9,300');
  const parent = page.locator('.budget-row').filter({ hasText: '吃飯' }).first(), inside = page.locator('.budget-row').filter({ hasText: '飲料' });
  await expect(parent).toContainText('2,300');
  await expect(inside).toContainText('超出');
  await expect(inside).toContainText('200');

  // 沒有總預算時加起來是 3,000，不是 3,500。
  const total = (await budgets(page, '2026-12')).find((budget) => !budget.categoryId)!;
  await hero(page).getByRole('button', { name: '調整預算' }).click();
  await page.getByRole('dialog').getByRole('button', { name: '刪除' }).click();
  const confirm = page.getByRole('dialog', { name: '刪除這筆預算？' });
  await expect(confirm).toContainText('10,000');
  await confirm.getByRole('button', { name: '刪除' }).click();
  await expect(hero(page).getByRole('progressbar', { name: '各分類合計' })).toHaveAttribute('aria-valuetext', '已花 700，預算 3,000');
  expect((await budgets(page, '2026-12')).map((budget) => budget.id)).not.toContain(total.id);
});

test('沿用上個月，沒收到回應時說不確定，重試也不會變成兩筆', async ({ authedPage: page, testUser }) => {
  await page.clock.setFixedTime(new Date('2026-12-15T04:00:00Z'));
  const food = await createE2EExpenseCategory(testUser.id, '吃飯');
  await callApi(page, 'POST', '/api/budgets', { categoryId: null, amount: 20000, yearMonth: '2026-11' });
  await callApi(page, 'POST', '/api/budgets', { categoryId: food, amount: 6000, yearMonth: '2026-11' });
  await page.goto('/finance/budget');
  await page.getByRole('button', { name: '沿用 11 月的預算' }).click();
  const dialog = page.getByRole('dialog');
  await expect(dialog).toBeVisible(); // isVisible() 不會等
  if (await dialog.getByText('第 1 步，共 3 步').isVisible()) await dialog.getByRole('button', { name: '下一步' }).click();
  await expect(dialog.getByLabel('總預算')).toHaveValue('20,000');
  await dialog.getByRole('button', { name: '下一步' }).click();

  // 伺服器存好了，回應在路上斷掉。
  let cut = true;
  await page.route('**/api/budgets', async (route) => {
    if (route.request().method() !== 'POST' || !cut) return route.fallback();
    cut = false;
    await route.fetch();
    await route.abort();
  });
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog.getByRole('alert')).toContainText('不確定有沒有存好');
  await dialog.getByRole('button', { name: '再試一次' }).click();
  await expect(dialog).toBeHidden();
  expect((await budgets(page, '2026-12')).map((budget) => Number(budget.amount)).sort((a, b) => a - b)).toEqual([6000, 20000]);
});

test('檢視者看得到預算，沒有修改的按鈕', async ({ authedPage: page }) => {
  await page.clock.setFixedTime(new Date('2026-12-15T04:00:00Z'));
  await callApi(page, 'POST', '/api/budgets', { categoryId: null, amount: 5000, yearMonth: '2026-12' });
  await page.route('**/api/ledgers', async (route) => {
    const response = await route.fetch();
    await route.fulfill({ response, json: (await response.json()).map((row: object) => ({ ...row, role: 'viewer' })) });
  });
  await page.goto('/finance/budget');
  await expect(bar(page)).toBeVisible();
  for (const name of ['調整預算', '新增分類預算', /^重新設定/, '設定預算']) await expect(page.getByRole('main').getByRole('button', { name })).toHaveCount(0);
  await page.unrouteAll({ behavior: 'ignoreErrors' });
});

test('預算在別的地方剛改過：並排給使用者選，刪除時再問一次', async ({ authedPage: page }) => {
  const month = new Date().toLocaleDateString('sv-SE', { timeZone: 'Asia/Taipei' }).slice(0, 7);
  const { id } = await callApi<{ id: string }>(page, 'POST', '/api/budgets', { categoryId: null, amount: 30000, yearMonth: month });
  const elsewhere = (amount: number) => callApi(page, 'PUT', `/api/budgets/${id}`, { categoryId: null, amount, yearMonth: month });
  const saved = async () => (await callApi<{ amount: number }[]>(page, 'GET', `/api/budgets?yearMonth=${month}`)).map((row) => row.amount);
  const compare = page.getByRole('dialog', { name: '這筆剛才在別的地方改過' });
  await page.goto('/finance/budget');
  await page.getByRole('button', { name: '調整預算' }).click();
  await page.getByRole('dialog').getByLabel('總預算').fill('45000');
  await elsewhere(40000);
  await page.getByRole('button', { name: '存好修改' }).click();
  await expect(compare.getByRole('row').nth(1)).toContainText(/40,000.*45,000/);
  expect(await saved()).toEqual([40000]);
  await compare.getByRole('button', { name: '改用現在的內容' }).click();
  await expect(page.getByRole('dialog').getByLabel('總預算')).toHaveValue('40,000');

  await page.getByRole('button', { name: '刪除' }).click();
  await elsewhere(42000);
  const confirm = page.getByRole('dialog', { name: /刪除/ });
  await confirm.getByRole('button', { name: '刪除' }).click();
  await expect(confirm).toContainText('42,000');
  expect(await saved()).toEqual([42000]);
  await confirm.getByRole('button', { name: '刪除' }).click();
  await expect(page.getByRole('dialog')).toHaveCount(0);
  expect(await saved()).toEqual([]);
});
