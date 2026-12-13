import { expect, test } from './support/fixtures';
import { createE2EExpenseCategory, createE2ETransaction } from './support/testUser';
import { getInvoiceDetail, importInvoices, listInvoices, setInvoiceBinding, updateInvoiceAllocation, writeInvoices } from '../../lib/invoiceStore';

test('transactions open the bound invoice in place and refresh a released link', async ({ authedPage: page, testUser }) => {
  const issueDate = '2026-11-13';
  const categoryId = await createE2EExpenseCategory(testUser.id, '發票驗收餐飲');
  const householdCategoryId = await createE2EExpenseCategory(testUser.id, '發票驗收家用品');
  const transactionId = await createE2ETransaction(testUser.id, {
    date: issueDate, amount: 120, originalAmount: 120, note: '發票驗收交易',
  });
  writeInvoices(testUser.id, () => importInvoices(testUser.id, '11512', [{
    invoiceNumber: 'AB00150120',
    issueDate,
    issuedAt: issueDate + 'T13:00:00+08:00',
    sellerName: '發票驗收商店',
    sellerId: '',
    invoiceTotal: 150,
    detailsDiscountTotal: '0',
    items: [
      { name: '餅乾', quantity: '2', unitPrice: '50', subtotal: '100', adjustedSubtotal: '100' },
      { name: '飲料', quantity: '1', unitPrice: '50', subtotal: '50', adjustedSubtotal: '50' },
    ],
  }]));
  const { id } = listInvoices(testUser.id, null, 1, 10).invoices[0];
  setInvoiceBinding(testUser.id, id, transactionId);
  const invoice = getInvoiceDetail(testUser.id, id);
  updateInvoiceAllocation(testUser.id, id, {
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

  await page.goto('/finance/transactions?page=1&limit=10&type=expense&dateFrom=2026-11-01&dateTo=2026-11-30');
  const open = page.getByRole('button', { name: '查看發票 AB00150120（發票驗收商店）明細' });
  await expect(open).toBeVisible();
  const transactionUrl = page.url();

  const dialog = page.getByRole('dialog', { name: '發票明細' });
  const close = dialog.getByRole('button', { name: '關閉發票明細' });
  expect(detailReads).toBe(0);
  await open.click();
  await expect(dialog.getByText('開立日期 2026-11-13')).toBeVisible();
  await expect(dialog.locator('dd')).toHaveText([/150/, /120/, /30/]);
  await expect(dialog.getByText('餅乾', { exact: true })).toBeVisible();
  await expect(dialog.getByText(/實付.*90/)).toBeVisible();
  expect(detailReads).toBe(1);

  // Each item's category can be adjusted on its own from the transaction.
  const cookieCategory = dialog.getByLabel('餅乾 支出分類');
  const drinkCategory = dialog.getByLabel('飲料 支出分類');
  await expect(cookieCategory).toHaveValue(categoryId);
  await expect(drinkCategory).toHaveValue('');
  await drinkCategory.selectOption(householdCategoryId);
  await expect(dialog.getByRole('status')).toHaveText('已儲存');
  await expect(drinkCategory).toHaveValue(householdCategoryId);
  const recategorized = getInvoiceDetail(testUser.id, id);
  expect(recategorized.items.map((item) => item.categoryId)).toEqual([categoryId, householdCategoryId]);
  expect(recategorized.items.map((item) => item.manualAmount)).toEqual([90, 30]);
  expect(recategorized.voucherAmount).toBe(30);

  // A failed save keeps the previous category and says why.
  await page.route('**' + endpoint, (route) => route.request().method() === 'PATCH'
    ? route.fulfill({ status: 503, json: { error: '分類儲存失敗 fixture' } })
    : route.continue(), { times: 1 });
  await cookieCategory.selectOption(householdCategoryId);
  await expect(dialog.getByRole('alert')).toHaveText('分類儲存失敗 fixture');
  await expect(cookieCategory).toHaveValue(categoryId);
  expect(getInvoiceDetail(testUser.id, id).items[0].categoryId).toBe(categoryId);

  await close.click();
  await expect(dialog).toBeHidden();
  await expect(open).toBeFocused();
  await expect(page).toHaveURL(transactionUrl);

  await page.setViewportSize({ width: 390, height: 844 });
  await page.route('**' + endpoint, (route) => route.fulfill({ status: 503, json: { error: 'fixture' } }), { times: 1 });
  await open.click();
  await expect(dialog.getByRole('alert')).toHaveText('目前無法載入發票明細。');
  await dialog.getByRole('button', { name: '重試' }).click();
  await expect(dialog.getByText('飲料', { exact: true })).toBeVisible();
  await expect(dialog.getByLabel('飲料 支出分類')).toHaveValue(householdCategoryId);
  await close.click();
  await expect(open).toBeFocused();
  await expect(page).toHaveURL(transactionUrl);

  setInvoiceBinding(testUser.id, id, null);
  const note = page.getByText('發票驗收交易', { exact: true }).filter({ visible: true });
  const transactionCard = note.locator('xpath=ancestor::li[1]');
  const pageEndpoint = '**/api/transactions?*';
  await page.route(pageEndpoint, (route) => route.fulfill({ status: 503, json: { error: 'fixture' } }), { times: 1 });
  await open.click();
  await expect(dialog.getByRole('status')).toHaveText('這張發票的綁定已變更。');
  await expect(dialog.getByRole('alert')).toHaveText('目前無法更新交易記錄。');
  await expect(dialog.getByText('餅乾', { exact: true })).toHaveCount(0);
  await expect(page.locator('button').filter({ hasText: 'AB00150120 · 發票驗收商店' })).toHaveCount(0);
  await expect(note).toBeVisible();

  let finishRefresh!: () => void;
  const refreshGate = new Promise<void>((resolve) => { finishRefresh = resolve; });
  await page.route(pageEndpoint, async (route) => {
    await refreshGate;
    await route.continue();
  }, { times: 1 });
  try {
    await Promise.all([
      page.waitForRequest(pageEndpoint),
      dialog.getByRole('button', { name: '重試' }).click(),
    ]);
    await expect(dialog.getByRole('status')).toHaveText(/正在更新交易記錄/);
    await close.click();
    await expect(dialog).toBeHidden();
    await expect(transactionCard).toBeFocused();
  } finally {
    finishRefresh();
  }
  await expect(open).toHaveCount(0);
  await expect(note).toBeVisible();
  await expect(transactionCard).toBeFocused();
  await expect(page).toHaveURL(transactionUrl);
});
