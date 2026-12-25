// tests/e2e/support/transactionForm.ts — 操作記一筆與編輯交易的表單（電腦版面）
import { expect, type Locator, type Page } from '@playwright/test';
import { callApi } from './api';

/** 選第一個建議的分類。測試不在意是哪一個時使用。 */
export async function pickAnyCategory(dialog: Locator) {
  await dialog.getByRole('group', { name: '建議' }).getByRole('button').first().click();
  await expect(dialog.locator('#transaction-category')).not.toHaveAttribute('data-value', '');
}

/** 從「全部分類」搜尋名稱並選取。 */
export async function pickCategory(dialog: Locator, category: { id: string; name: string }) {
  await dialog.locator('#transaction-category').click();
  await dialog.getByRole('searchbox').fill(category.name);
  await dialog.locator(`.txf-option[data-value="${category.id}"]`).click();
  await expect(dialog.locator('#transaction-category')).toHaveAttribute('data-value', category.id);
}

/** 單選鈕藏在文字後面，點看得到的那塊文字。 */
export async function pickType(dialog: Locator, name: '支出' | '收入' | '轉帳') {
  await dialog.locator('label').filter({ hasText: name }).filter({ has: dialog.page().getByRole('radio') }).click();
  await expect(dialog.getByRole('radio', { name, exact: true })).toBeChecked();
}

/** 新增是「存好」，編輯是「存好修改」。 */
export const saveButton = (dialog: Locator) => dialog.getByRole('button', { name: /^存好(修改)?$/ });

export const form = (page: Page) => page.getByRole('dialog', { name: '記一筆' });
export const amount = (page: Page) => page.locator('#transaction-amount');
/** 帳本清單讀回來，快捷鍵才有作用。 */
export const ready = (page: Page) => expect(page.getByRole('combobox', { name: '目前帳本' })).toHaveValue(/.+/);

export type Row = { id: string; type: string; amount: number; originalAmount: number; currency: string; fxFee: number; fxRate: string; date: string; note: string; accountId: string; categoryId: string; isFxFee: boolean };
export const rows = async (page: Page) => (await callApi<{ data: Row[] }>(page, 'GET', '/api/transactions')).data;
export const amounts = async (page: Page) => (await rows(page)).map((row) => Number(row.amount)).sort((a, b) => a - b);

/** 交易頁：按一列打開明細，再按編輯。 */
export async function openEdit(page: Page, row: Locator) {
  await row.click();
  await page.getByRole('button', { name: '編輯這筆' }).click();
  const dialog = page.getByRole('dialog', { name: '編輯交易' });
  await expect(dialog).toBeVisible();
  return dialog;
}

export async function openHere(page: Page) {
  await ready(page);
  await page.keyboard.press('Alt+n');
  await expect(form(page)).toBeVisible();
  // 分類讀到了，建議才會出現。
  await expect(page.getByRole('group', { name: '建議' }).getByRole('button').first()).toBeVisible();
}

export const drafts = (page: Page) => page.evaluate(() => Object.keys(localStorage).filter((key) => key.startsWith('assetpilot.transactionDraft.')).length);
export const newAccount = async (page: Page, name: string, more: object = {}) =>
  (await callApi<{ id: string }>(page, 'POST', '/api/accounts', { name, category: 'bank', currency: 'TWD', initialBalance: 0, ...more })).id;
