import { expect, test } from './support/fixtures';
import { createE2EExpenseCategory, createE2ETransaction } from './support/testUser';
import { getInvoice, importInvoice, updateInvoice } from './support/api';

test('transactions open the bound invoice in place and refresh a released link', async ({ authedPage: page, testUser }) => {
  const issueDate = '2026-11-13';
  const categoryId = await createE2EExpenseCategory(testUser.id, '發票驗收餐飲');
  const householdCategoryId = await createE2EExpenseCategory(testUser.id, '發票驗收家用品');
  const transactionId = await createE2ETransaction(testUser.id, {
    date: issueDate, amount: 120, originalAmount: 120, note: '發票驗收交易',
  });
  const id = await importInvoice(testUser.id, {
    number: 'AB00150120', issueDate, seller: '發票驗收商店', total: 150,
    items: [
      { name: '餅乾', quantity: '2', unitPrice: '50', subtotal: '100' },
      { name: '飲料', quantity: '1', unitPrice: '50', subtotal: '50' },
    ],
  });
  const invoice = await updateInvoice(page, id, { transactionId });
  await updateInvoice(page, id, {
    allocationMethod: 'manual',
    voucherAmount: 30,
    items: invoice.items.map((item, index) => ({
      id: item.id, categoryId: index === 0 ? categoryId : null, manualAmount: index === 0 ? 90 : 30,
    })),
  });

  let detailReads = 0;
  const endpoint = '/api/invoices/' + id;
  page.on('request', (request) => {
    if (request.method() === 'GET' && new URL(request.url()).pathname === endpoint) detailReads += 1;
  });

  await page.goto('/finance/transactions?type=expense&dateFrom=2026-11-01&dateTo=2026-11-30');
  const row = page.locator('[data-tx]').filter({ hasText: '發票驗收交易' });
  const open = row.getByRole('button', { name: /發票驗收交易/ });
  await expect(row.getByText('有發票')).toBeAttached();
  const transactionUrl = page.url();

  const detail = page.getByRole('complementary', { name: '交易明細' });
  const invoiceCard = page.getByRole('region', { name: '發票', exact: true });
  expect(detailReads).toBe(0);
  await open.click();
  await expect(invoiceCard).toContainText('AB-00150120');
  await expect(invoiceCard).toContainText('發票驗收商店 · 2026/11/13 開立');
  await expect(invoiceCard.locator('dd')).toHaveText([/150/, /120/, /30/]);
  await expect(invoiceCard.getByText('餅乾')).toBeVisible();
  await expect(invoiceCard.getByText(/實付.*90/)).toBeVisible();
  expect(detailReads).toBe(1);
  await expect(page).toHaveURL(new RegExp(`tx=${transactionId}`));

  // Each item's category can be adjusted on its own from the transaction.
  await invoiceCard.getByRole('button', { name: '改品項分類' }).click();
  const cookieCategory = invoiceCard.getByLabel('餅乾 的分類');
  const drinkCategory = invoiceCard.getByLabel('飲料 的分類');
  await expect(cookieCategory).toHaveValue(categoryId);
  await expect(drinkCategory).toHaveValue('');
  await drinkCategory.selectOption(householdCategoryId);
  await expect(page.getByRole('status').filter({ hasText: '品項分類已儲存' })).toBeVisible();
  await expect(drinkCategory).toHaveValue(householdCategoryId);
  const recategorized = await getInvoice(page, id);
  expect(recategorized.items.map((item) => item.categoryId)).toEqual([categoryId, householdCategoryId]);
  expect(recategorized.items.map((item) => item.manualAmount)).toEqual([90, 30]);
  expect(recategorized.voucherAmount).toBe(30);

  // A failed save keeps the previous category and says why.
  await page.route('**' + endpoint, (route) => route.request().method() === 'PATCH'
    ? route.fulfill({ status: 503, json: { error: '分類儲存失敗 fixture' } })
    : route.continue(), { times: 1 });
  await cookieCategory.selectOption(householdCategoryId);
  await expect(invoiceCard.getByRole('alert')).toHaveText('分類儲存失敗 fixture');
  await expect(cookieCategory).toHaveValue(categoryId);
  expect((await getInvoice(page, id)).items[0].categoryId).toBe(categoryId);

  await detail.getByRole('button', { name: '關閉明細' }).click();
  await expect(detail).toBeHidden();
  await expect(open).toBeFocused();
  await expect(page).toHaveURL(transactionUrl);

  // 手機：同一份內容放在滑出的面板裡。
  await page.setViewportSize({ width: 390, height: 844 });
  const sheet = page.getByRole('dialog', { name: '交易明細' });
  await page.route('**' + endpoint, (route) => route.fulfill({ status: 503, json: { error: 'fixture' } }), { times: 1 });
  await open.click();
  await expect(invoiceCard.getByRole('alert')).toContainText('發票內容讀不到');
  await invoiceCard.getByRole('button', { name: '再試一次' }).click();
  await expect(invoiceCard.getByText('飲料')).toBeVisible();
  await invoiceCard.getByRole('button', { name: '改品項分類' }).click();
  await expect(invoiceCard.getByLabel('飲料 的分類')).toHaveValue(householdCategoryId);
  await sheet.getByRole('button', { name: '關閉' }).click();
  await expect(sheet).toBeHidden();
  await expect(open).toBeFocused();
  await expect(page).toHaveURL(transactionUrl);

  // 發票在別處解除綁定：不顯示不屬於這筆的內容，更新失敗時清單留著，再試一次就會消失。
  await updateInvoice(page, id, { transactionId: null });
  const pageEndpoint = '**/api/transactions?*';
  await page.route(pageEndpoint, (route) => route.fulfill({ status: 503, json: { error: 'fixture' } }), { times: 1 });
  await open.click();
  await expect(invoiceCard.getByRole('alert')).toContainText('這張發票已經改綁到別的支出，或被解除綁定了。');
  await expect(invoiceCard.getByText('餅乾')).toHaveCount(0);
  const reload = invoiceCard.getByRole('button', { name: '更新這筆交易' });
  await reload.click();
  await expect(page.getByText('沒辦法更新，下面是剛才的內容。')).toBeAttached();
  await expect(sheet.getByText('發票驗收交易')).toBeVisible();

  let finishRefresh!: () => void;
  const refreshGate = new Promise<void>((resolve) => { finishRefresh = resolve; });
  await page.route(pageEndpoint, async (route) => {
    await refreshGate;
    await route.continue();
  }, { times: 1 });
  try {
    await Promise.all([page.waitForRequest(pageEndpoint), reload.click()]);
    await sheet.getByRole('button', { name: '關閉' }).click();
    await expect(sheet).toBeHidden();
    await expect(open).toBeFocused();
  } finally {
    finishRefresh();
  }
  await expect(row.getByText('有發票')).toHaveCount(0);
  await expect(row).toBeVisible();
  await expect(open).toBeFocused();
  await expect(page).toHaveURL(transactionUrl);
});

test('an invoice can be bound, released and bound again from the transaction', async ({ authedPage: page, testUser }) => {
  // 兩筆金額相同時不會自動綁定，要自己選。
  const first = await createE2ETransaction(testUser.id, { date: '2026-11-13', amount: 88, originalAmount: 88, note: '第一杯' });
  await createE2ETransaction(testUser.id, { date: '2026-11-13', amount: 88, originalAmount: 88, note: '第二杯' });
  const id = await importInvoice(testUser.id, {
    number: 'AB00150121', issueDate: '2026-11-13', seller: '巷口飲料', total: 88, items: [{ name: '紅茶', quantity: '1', unitPrice: '88', subtotal: '88' }],
  });
  const boundTo = async () => (await getInvoice(page, id)).transactionId;
  await page.goto(`/finance/transactions?tx=${first}`);
  await page.getByRole('button', { name: '綁定發票' }).click();
  await page.getByRole('dialog', { name: '綁定哪一張發票？' }).getByRole('button', { name: /巷口飲料/ }).click();
  const invoiceCard = page.getByRole('region', { name: '發票', exact: true });
  await expect(invoiceCard.getByText('紅茶')).toBeVisible();
  expect(await boundTo()).toBe(first);

  await invoiceCard.getByRole('button', { name: '解除綁定' }).click();
  await expect(page.getByRole('button', { name: '綁定發票' })).toBeVisible();
  expect(await boundTo()).toBeNull();
  await page.getByRole('button', { name: '重新綁定' }).click();
  await expect(invoiceCard.getByText('紅茶')).toBeVisible();
  expect(await boundTo()).toBe(first);
});
