// tests/e2e/budget.test.ts — 預算（issue #264）
import { test, expect } from './support/fixtures';

test('user can create and edit a monthly budget end-to-end', async ({ authedPage }) => {
  await authedPage.goto('/finance/budget');
  // AppLayout 補的 sr-only <h1> 與可見標題文字相同，取第一個即可。
  await expect(authedPage.getByRole('heading', { name: '預算管理' }).first()).toBeVisible();

  await authedPage.getByRole('button', { name: '新增預算' }).click();

  const dialog = authedPage.getByRole('dialog');
  await expect(dialog.getByText('新增預算')).toBeVisible();
  await dialog.getByLabel('預算金額 *').fill('5000');
  await dialog.getByRole('button', { name: '儲存' }).click();

  await expect(dialog).toBeHidden();
  await expect(authedPage.getByText('（總預算）')).toBeVisible();
  await expect(authedPage.getByText('NT$ 5,000').first()).toBeVisible();

  await authedPage.getByRole('button', { name: '編輯預算' }).click();
  await dialog.getByLabel('預算金額 *').fill('6000');
  await dialog.getByRole('button', { name: '儲存' }).click();
  await expect(dialog).toBeHidden();
  await expect(authedPage.getByText('NT$ 6,000').first()).toBeVisible();
});

test('月底午夜前打開編輯，午夜後儲存，預算仍留在原本的月份', async ({ authedPage: page, baseURL }) => {
  const created = await page.request.post('/api/budgets', {
    headers: { Origin: new URL(baseURL!).origin }, data: { categoryId: null, amount: 5000, yearMonth: '2026-12' },
  });
  expect(created.ok(), await created.text()).toBeTruthy();

  await page.clock.setFixedTime(new Date('2026-12-31T15:59:00Z')); // 臺北 23:59
  await page.goto('/finance/budget');
  await expect(page.getByText('2026 年 12 月')).toBeVisible();
  await page.getByRole('button', { name: '編輯預算' }).click();
  const dialog = page.getByRole('dialog');
  await page.clock.setFixedTime(new Date('2026-12-31T16:01:00Z')); // 臺北 1 月 1 日 00:01
  await dialog.getByLabel('預算金額 *').fill('6000');
  await dialog.getByRole('button', { name: '儲存' }).click();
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
  await expect(page.getByText('NT$ 1,212').first()).toBeVisible(); // 先看到正確的
  await late;
  await page.waitForTimeout(500);
  expect(await page.getByText('NT$ 1,212').count(), '標題是 12 月，內容變成 1 月的預算').toBeGreaterThan(0);
});
