// tests/e2e/categories.test.ts — 分類
import type { Page } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { callApi } from './support/api';
import { test, expect } from './support/fixtures';
import { createE2EExpenseCategory, createE2ETransaction } from './support/testUser';
import { forceTheme } from './support/theme';

interface Category { id: string; name: string; type: string; color: string | null; parentId: string }
const today = () => new Date(Date.now() + 8 * 3_600_000).toISOString().slice(0, 10);
const categories = (page: Page) => callApi<Category[]>(page, 'GET', '/api/categories');
const inUse = async (page: Page, id: string) => (await callApi<{ total: number }>(page, 'GET', `/api/transactions?categoryId=${id}&limit=1`)).total;
const row = (page: Page, name: string) => page.locator('[data-categories]').getByRole('button', { name });

test('新增、改名、換顏色、搬到別的父分類，都真的存好', async ({ authedPage: page, testUser }) => {
  await createE2EExpenseCategory(testUser.id, '測試甲');
  await createE2EExpenseCategory(testUser.id, '測試乙');
  await page.goto('/finance/categories');
  await page.getByRole('button', { name: '新增分類' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByRole('textbox', { name: '名稱' }).fill('測試甲');
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog.getByText('已經有「測試甲」了')).toBeVisible();
  await dialog.getByRole('textbox', { name: '名稱' }).fill('巷口咖啡');
  await dialog.getByLabel('放在哪裡').selectOption({ label: '「測試甲」底下' });
  await dialog.getByRole('radio', { name: '深藍色' }).check();
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog).toBeHidden();
  const find = async (name: string) => (await categories(page)).find((category) => category.name === name);
  const [first, second] = [await find('測試甲'), await find('測試乙')];
  expect(await find('巷口咖啡')).toMatchObject({ parentId: first!.id, color: '#26567f', type: 'expense' });

  await row(page, '巷口咖啡').click();
  await dialog.getByRole('textbox', { name: '名稱' }).fill('巷口咖啡店');
  await dialog.getByLabel('放在哪裡').selectOption({ label: '「測試乙」底下' });
  await dialog.getByRole('radio', { name: '自動，依名稱' }).check();
  await dialog.getByRole('button', { name: '存好修改' }).click();
  await expect(dialog).toBeHidden();
  await expect(row(page, '巷口咖啡店')).toBeVisible();
  expect(await find('巷口咖啡店')).toMatchObject({ parentId: second!.id, color: '#94a3b8' });
});

test('有子分類的不能再搬；可以直接加子分類、調整順序', async ({ authedPage: page, testUser }) => {
  await createE2EExpenseCategory(testUser.id, '測試1號'); // 順位相同時照名稱排
  const second = await createE2EExpenseCategory(testUser.id, '測試2號');
  await createE2EExpenseCategory(testUser.id, '巷口咖啡店', second);
  await page.goto('/finance/categories');
  const dialog = page.getByRole('dialog');
  await row(page, '測試2號').click();
  await expect(dialog.getByLabel('放在哪裡')).toBeDisabled();
  await dialog.getByRole('button', { name: '新增子分類' }).click();
  await expect(dialog.getByLabel('放在哪裡')).toHaveValue(second);
  await dialog.getByRole('textbox', { name: '名稱' }).fill('手沖');
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(row(page, '手沖')).toBeVisible();
  await expect(dialog).toBeHidden();

  await page.getByRole('button', { name: '調整順序' }).click();
  await dialog.getByRole('button', { name: '把「測試2號」移到最上面' }).click();
  await dialog.getByLabel('要排哪一層').selectOption({ label: '「測試2號」底下' });
  await dialog.getByRole('button', { name: '把「手沖」往上移' }).click();
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog).toBeHidden();
  const names = (await categories(page)).filter(({ type }) => type === 'expense');
  expect(names.filter(({ parentId }) => !parentId)[0].name).toBe('測試2號');
  expect(names.filter(({ parentId }) => parentId === second).map(({ name }) => name)).toEqual(['手沖', '巷口咖啡店']);
});

test('看得到今年用了幾筆；有交易的先改到別的分類再刪，金額不變', async ({ authedPage: page, testUser }) => {
  const parent = await createE2EExpenseCategory(testUser.id, '測試甲'), child = await createE2EExpenseCategory(testUser.id, '測試小項', parent);
  const target = await createE2EExpenseCategory(testUser.id, '測試乙');
  for (const [categoryId, amount] of [[parent, 100], [child, 250]] as const) await createE2ETransaction(testUser.id, { type: 'expense', amount, date: today(), categoryId });
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 70, date: '2020-01-05', categoryId: child });
  await callApi(page, 'POST', '/api/recurring', { type: 'expense', amount: 100, currency: 'TWD', fxRate: 1, categoryId: child, accountId: null, frequency: 'monthly', startDate: '2036-01-01', note: '健身房' });
  // 筆數由伺服器算，不讀交易。
  const read: string[] = [];
  page.on('request', (request) => { if (request.url().includes('/api/transactions?')) read.push(request.url()); });
  await page.goto('/finance/categories');
  await expect(row(page, '測試甲')).toContainText('2 筆');
  await expect(row(page, '測試小項')).toContainText('1 筆');
  await row(page, '測試甲').click();
  const dialog = page.getByRole('dialog');
  await expect(dialog).toContainText('今年 2 筆，全部 3 筆');
  await expect(dialog.getByRole('link', { name: '看這些交易' })).toHaveAttribute('href', `/finance/transactions?categoryId=${parent}`);
  await dialog.getByRole('button', { name: '刪除' }).click();
  const confirm = page.getByRole('dialog', { name: '刪除「測試甲」？' });
  await expect(confirm).toContainText('共有 3 筆交易');
  expect(read).toEqual([]);
  await expect(confirm).toContainText('會一起刪除 1 個子分類：測試小項');
  await expect(confirm).toContainText('固定收支「健身房」也用這個分類');
  await confirm.getByRole('button', { name: '改好並刪除' }).click();
  await expect(confirm.getByText('先選要改到哪個分類')).toBeVisible();
  await expect(confirm.getByRole('option', { name: '測試小項' })).toHaveCount(0);
  await confirm.getByLabel('改到哪個分類').selectOption({ label: '測試乙' });
  await confirm.getByRole('button', { name: '改好並刪除' }).click();
  await expect(confirm).toBeHidden();
  await expect(row(page, '測試甲')).toHaveCount(0);
  await expect(row(page, '測試乙')).toContainText('2 筆');
  expect(await inUse(page, target)).toBe(3);
  const list = await callApi<{ items: { amount: number }[] }>(page, 'GET', `/api/transactions?categoryId=${target}`);
  expect(list.items.map(({ amount }) => Number(amount)).sort((a, b) => a - b)).toEqual([70, 100, 250]);
  expect((await categories(page)).some(({ id }) => id === parent || id === child)).toBe(false);
});

test('改到一半斷線時不說已刪除，再試一次會接著做完；新增沒收到回應也只有一筆', async ({ authedPage: page, testUser }) => {
  const old = await createE2EExpenseCategory(testUser.id, '測試甲'), target = await createE2EExpenseCategory(testUser.id, '測試乙');
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 100, date: today(), categoryId: old });
  await page.goto('/finance/categories');
  await row(page, '測試甲').click();
  await page.getByRole('dialog').getByRole('button', { name: '刪除' }).click();
  const confirm = page.getByRole('dialog', { name: '刪除「測試甲」？' });
  // 交易已經改好，回應卻沒有送到。
  await page.route('**/api/transactions/batch-update', async (route) => { await route.fetch(); await route.abort(); }, { times: 1 });
  await confirm.getByLabel('改到哪個分類').selectOption({ label: '測試乙' });
  await confirm.getByRole('button', { name: '改好並刪除' }).click();
  await expect(confirm.getByRole('alert')).toContainText('不確定做到哪裡');
  expect(await inUse(page, target)).toBe(1);
  await confirm.getByRole('button', { name: '再試一次' }).click();
  await expect(confirm).toBeHidden();
  expect((await categories(page)).some(({ id }) => id === old)).toBe(false);

  await page.getByRole('button', { name: '新增分類' }).click();
  const dialog = page.getByRole('dialog', { name: '新增分類' });
  await page.route('**/api/categories', async (route) => {
    if (route.request().method() !== 'POST') return route.fallback();
    await route.fetch();
    return route.fulfill({ status: 200, contentType: 'text/html', body: '<html>請先登入 Wi-Fi</html>' });
  });
  await dialog.getByRole('textbox', { name: '名稱' }).fill('只要一個');
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog.getByRole('alert')).toBeVisible();
  await expect(dialog.getByRole('textbox', { name: '名稱' })).toHaveValue('只要一個');
  await page.unroute('**/api/categories');
  await dialog.getByRole('button', { name: '再試一次' }).click();
  await expect(dialog).toBeHidden();
  expect((await categories(page)).filter(({ name }) => name === '只要一個')).toHaveLength(1);
});

test('檢視者只能看，點了去看交易；一百個分類可以搜尋', async ({ authedPage: page, testUser }) => {
  const parent = await createE2EExpenseCategory(testUser.id, '測試甲');
  await page.route('**/api/categories?usage=1', (route) => route.fulfill({ json: [
    { id: parent, name: '測試甲', type: 'expense', color: null, isDefault: false, sortOrder: 0, parentId: '', usedCount: 1234, usedThisYear: 1200 },
    ...Array.from({ length: 99 }, (_, index) => ({ id: `c${index}`, name: `小項 ${index}`, type: 'expense', color: null, isDefault: false, sortOrder: index, parentId: index % 9 ? `c${index - (index % 9)}` : '', usedCount: 0, usedThisYear: 0 })),
  ] }));
  await page.route('**/api/ledgers', (route) => route.fulfill({ json: [{ id: 'shared-viewer', name: '林家的共用帳本', isPersonal: false, isShared: true, role: 'viewer', timezone: 'Asia/Taipei' }, { id: `personal:${testUser.id}`, name: '', isPersonal: true, isShared: false, role: 'owner', timezone: 'Asia/Taipei' }] }));
  await page.addInitScript(() => localStorage.setItem('assetpilot.active-ledger-id', 'shared-viewer'));
  await page.goto('/finance/categories');
  const list = page.locator('[data-categories]');
  await expect(list.getByRole('link', { name: '測試甲' })).toHaveAttribute('href', new RegExp(`categoryId=${parent}&dateFrom=\\d{4}-01-01`));
  await expect(list.getByRole('link', { name: '測試甲' })).toContainText('1,200 筆');
  await expect(page.getByRole('button', { name: /新增分類|調整順序/ })).toHaveCount(0);
  await page.getByRole('searchbox', { name: '搜尋分類' }).fill('小項 13');
  await expect(list.getByRole('link')).toHaveText([/小項 9/, /小項 13/]);
  await page.getByRole('searchbox', { name: '搜尋分類' }).fill('沒有這個');
  await page.getByRole('button', { name: '清除搜尋' }).last().click();
  await expect(list.getByRole('link')).toHaveCount(100);
});

for (const theme of ['light', 'dark'] as const) {
  test(`清單、表單、刪除都沒有重大無障礙問題（${theme}）`, async ({ authedPage: page, testUser }, testInfo) => {
    await forceTheme(page, theme);
    const id = await createE2EExpenseCategory(testUser.id, '測試甲');
    await createE2EExpenseCategory(testUser.id, '測試小項', id);
    await createE2ETransaction(testUser.id, { type: 'expense', amount: 100, date: today(), categoryId: id });
    await page.goto('/finance/categories');
    await expect(row(page, '測試甲')).toContainText('1 筆');
    await assertNoSeriousA11yViolations(page, testInfo, `categories-${theme}`);
    await row(page, '測試甲').click();
    const dialog = page.getByRole('dialog');
    await expect(dialog.getByText('全部 1 筆')).toBeVisible();
    await page.waitForTimeout(400);
    await assertNoSeriousA11yViolations(page, testInfo, `category-form-${theme}`);
    await dialog.getByRole('button', { name: '刪除' }).click();
    await expect(page.getByLabel('改到哪個分類')).toBeVisible();
    await page.waitForTimeout(400);
    await assertNoSeriousA11yViolations(page, testInfo, `category-delete-${theme}`);
  });
}
