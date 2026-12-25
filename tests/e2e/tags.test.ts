// tests/e2e/tags.test.ts — 標籤
import type { Page } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { callApi } from './support/api';
import { test, expect } from './support/fixtures';
import { createE2EExpenseCategory, createE2ETransaction } from './support/testUser';
import { forceTheme } from './support/theme';

interface Tag { id: string; name: string; color: string; isActive: boolean; usageCount: number }
const tags = (page: Page) => callApi<Tag[]>(page, 'GET', '/api/tags');
const make = async (page: Page, name: string) => (await callApi<Tag>(page, 'POST', '/api/tags', { name })).id;
const stick = (page: Page, ids: string[], tagIds: string[]) => callApi(page, 'POST', '/api/transactions/batch-tags', { ids, action: 'add', tagIds });
const row = (page: Page, name: string) => page.locator('[data-tags]').getByRole('button', { name });
const today = () => new Date(Date.now() + 8 * 3_600_000).toISOString().slice(0, 10);

test('新增、改名、換顏色、停用、刪除都存好，刪除只拿掉標籤', async ({ authedPage: page, testUser }) => {
  await page.goto('/finance/tags');
  await page.getByRole('button', { name: '新增標籤' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByLabel('名稱').fill('家用');
  await dialog.getByRole('radio', { name: '藍綠色' }).check();
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog).toBeHidden();
  await expect(row(page, '家用')).toContainText('還沒用過');
  expect(await tags(page)).toMatchObject([{ name: '家用', color: '#279584', isActive: true }]);

  const [{ id }] = await tags(page), tx = await createE2ETransaction(testUser.id, { type: 'expense', amount: 300, date: today(), note: '水電' });
  await stick(page, [tx], [id]);
  await page.reload();
  await expect(row(page, '家用')).toContainText('1 筆');
  await row(page, '家用').click();
  await expect(dialog.getByRole('link', { name: '看這些交易' })).toHaveAttribute('href', `/finance/transactions?tagIds=${id}`);
  await dialog.getByLabel('名稱').fill('家裡的');
  await dialog.getByRole('switch', { name: '記帳時可以選' }).uncheck();
  await dialog.getByRole('button', { name: '存好修改' }).click();
  await expect(page.getByRole('heading', { name: '已停用' })).toBeVisible();
  expect(await tags(page)).toMatchObject([{ name: '家裡的', color: '#279584', isActive: false, usageCount: 1 }]);

  await row(page, '家裡的').click();
  await dialog.getByRole('button', { name: '刪除' }).click();
  const confirm = page.getByRole('dialog', { name: '刪除這個標籤？' });
  await expect(confirm).toContainText('會從 1 筆交易拿掉這個標籤，交易本身不會刪除');
  await confirm.getByRole('button', { name: '刪除' }).click();
  await expect(page.getByText('還沒有標籤')).toBeVisible();
  expect(await tags(page)).toEqual([]);
  expect((await callApi<{ total: number }>(page, 'GET', '/api/transactions')).total).toBe(1);
});

test('統計：合計一筆只算一次，可以選標籤與期間，較慢的舊結果不會蓋掉新的', async ({ authedPage: page, testUser }) => {
  const [home, trip, food] = [await make(page, '家用'), await make(page, '旅行'), await createE2EExpenseCategory(testUser.id, '測試餐飲')];
  const both = await createE2ETransaction(testUser.id, { type: 'expense', amount: 300, date: today(), categoryId: food });
  const one = await createE2ETransaction(testUser.id, { type: 'expense', amount: 50, date: today() }), old = await createE2ETransaction(testUser.id, { type: 'expense', amount: 9000, date: '2020-03-01' });
  await stick(page, [both], [home, trip]);
  await stick(page, [one, old], [home]);
  await page.goto('/finance/tags');
  const stats = page.locator('[data-tag-stats]'), total = stats.getByRole('region', { name: '合計（同一筆只算一次）' });
  await expect(total).toContainText('350');
  await expect(stats.getByRole('region', { name: '每個標籤' }).getByRole('listitem')).toHaveText([/家用.*350/, /旅行.*300/]);
  await stats.getByRole('button', { name: '家用' }).click();
  await stats.getByRole('button', { name: '旅行' }).click();
  await stats.getByText('全部都有').click();
  await expect(total).toContainText('300');
  await expect(total).toContainText('1 筆');
  await stats.locator('summary').first().click();
  await expect(stats.locator('details').first()).toContainText('測試餐飲');

  let release = () => {};
  const held = new Promise<void>((resolve) => { release = resolve; });
  await page.route(/tags\/stats\?tagIds/, async (route) => { await held; await route.continue().catch(() => {}); });
  await stats.getByLabel('期間').selectOption('all');
  await stats.getByLabel('期間').selectOption('month');
  await expect(total).toContainText('300');
  await stats.getByRole('button', { name: '旅行' }).click();
  await expect(total).toContainText('350');
  release();
  await page.waitForTimeout(500);
  await expect(total).toContainText('350');
});

test('存的時候沒收到回應：內容還在，再試一次也只有一個', async ({ authedPage: page }) => {
  await page.goto('/finance/tags');
  await page.getByRole('button', { name: '新增標籤' }).click();
  const dialog = page.getByRole('dialog');
  await page.route('**/api/tags', async (route) => {
    if (route.request().method() !== 'POST') return route.fallback();
    await route.fetch();
    return route.abort();
  });
  await dialog.getByLabel('名稱').fill('只要一個');
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog.getByRole('alert')).toContainText('不確定有沒有存好');
  await expect(dialog.getByLabel('名稱')).toHaveValue('只要一個');
  await dialog.getByRole('button', { name: '再試一次' }).click();
  await expect(dialog).toBeHidden();
  expect(await tags(page)).toHaveLength(1);
});

for (const theme of ['light', 'dark'] as const) {
  test(`清單、統計、表單、刪除都沒有重大無障礙問題（${theme}）`, async ({ authedPage: page, testUser }, testInfo) => {
    await forceTheme(page, theme);
    const id = await make(page, '家用');
    await stick(page, [await createE2ETransaction(testUser.id, { type: 'expense', amount: 300, date: today() })], [id, await make(page, '旅行')]);
    await page.goto('/finance/tags');
    await expect(page.locator('[data-tag-stats]')).toContainText('每個標籤');
    await assertNoSeriousA11yViolations(page, testInfo, `tags-${theme}`);
    await row(page, '家用').click();
    await page.waitForTimeout(400);
    await assertNoSeriousA11yViolations(page, testInfo, `tag-form-${theme}`);
    await page.getByRole('dialog').getByRole('button', { name: '刪除' }).click();
    await expect(page.getByRole('dialog', { name: '刪除這個標籤？' })).toBeVisible();
    await page.waitForTimeout(400);
    await assertNoSeriousA11yViolations(page, testInfo, `tag-delete-${theme}`);
  });
}
