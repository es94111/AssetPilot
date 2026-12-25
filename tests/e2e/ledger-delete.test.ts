// tests/e2e/ledger-delete.test.ts — 共用帳本改名與刪除：寫清楚會少掉什麼、輸入名稱才能按、刪完換回個人帳本
import { randomUUID } from 'node:crypto';
import type { Page } from '@playwright/test';
import { test as base, expect } from './support/fixtures';
import { query } from './support/db';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { ageE2ELogins, createE2ETestUser, deleteE2ETestUser } from './support/testUser';

/** 登入的人擁有的一本共用帳本，裡面有兩筆交易。 */
const test = base.extend<{ book: { id: string; name: string } }>({
  book: async ({ testUser }, use) => {
    const id = randomUUID(), name = `我們家 ${id.slice(0, 6)}`, now = Date.now();
    await query('INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at) VALUES ($1, $2, $3, $4, 1, $5, $5)', [id, name, testUser.id, `ledger-data:${id}`, now]);
    await query("INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES ($1, $2, 'owner', $3)", [id, testUser.id, now]);
    for (const n of [1, 2]) await query("INSERT INTO transactions (id, user_id, type, amount, original_amount, twd_amount, currency, date, account_id, note, created_at, updated_at) VALUES ($1, $2, 'expense', 10, 10, 10, 'TWD', '2026-12-01', '', '共用午餐', $3, $3)", [`${id}-${n}`, `ledger-data:${id}`, now]);
    await use({ id, name });
    await query('DELETE FROM transactions WHERE user_id = $1', [`ledger-data:${id}`]);
    await query('DELETE FROM financial_ledgers WHERE id = $1', [id]);
  },
});

const row = (page: Page, id: string) => page.locator(`[data-ledger="${id}"]`).getByRole('button');
const dialog = (page: Page) => page.getByRole('dialog');
const active = (page: Page) => page.getByRole('combobox', { name: '目前帳本', exact: true });
const left = async (id: string) => (await query('SELECT id FROM transactions WHERE user_id = $1', [`ledger-data:${id}`])).length;

async function open(page: Page, id: string) {
  await page.goto('/settings/ledgers');
  await row(page, id).click();
  await expect(page.locator(`[data-ledger-detail="${id}"]`)).toBeVisible();
}

test('改名之後，清單、側欄與操作紀錄都換成新的名稱', async ({ authedPage: page, book }) => {
  await open(page, book.id);
  await page.getByRole('button', { name: '改用這本記帳' }).click();
  await expect(active(page)).toHaveValue(book.id);
  await page.getByRole('button', { name: '改名', exact: true }).click();
  await dialog(page).getByRole('textbox', { name: '帳本名稱' }).fill('  ');
  await dialog(page).getByRole('button', { name: '存好' }).click();
  await expect(dialog(page).getByText('請寫一個名稱。')).toBeVisible();
  await dialog(page).getByRole('textbox', { name: '帳本名稱' }).fill('新的家');
  await dialog(page).getByRole('button', { name: '存好' }).click();
  await expect(dialog(page)).toHaveCount(0);
  await expect(row(page, book.id)).toContainText('新的家');
  await expect(active(page).locator('option:checked')).toHaveText('新的家');
  await expect(page.getByRole('region', { name: '操作紀錄' })).toContainText('把帳本改名成「新的家」');
});

test('刪除正在用的帳本：寫出幾筆、可以先匯出、名稱對了才能按，刪完換回個人帳本', async ({ authedPage: page, book, testUser }, testInfo) => {
  await open(page, book.id);
  await page.getByRole('button', { name: '改用這本記帳' }).click();
  await expect(active(page)).toHaveValue(book.id);
  await page.getByRole('button', { name: '刪除帳本' }).click();
  await expect(dialog(page)).toContainText('2 筆交易全部刪除');
  await expect(dialog(page)).toContainText('不能復原');
  await expect(dialog(page)).toContainText('接下來會換回你的個人帳本');
  await assertNoSeriousA11yViolations(page, testInfo, 'ledger-delete');

  const saved = page.waitForEvent('download');
  await dialog(page).getByRole('button', { name: '先匯出一份備份' }).click();
  expect((await saved).suggestedFilename()).toContain('ledger');

  const forever = dialog(page).getByRole('button', { name: '永久刪除帳本' });
  await expect(forever).toBeDisabled();
  await dialog(page).getByRole('textbox').fill('我們');
  await expect(forever).toBeDisabled();
  expect(await left(book.id)).toBe(2);
  await dialog(page).getByRole('textbox').fill(book.name);
  await forever.click();
  await expect(dialog(page)).toHaveCount(0);
  await expect(row(page, book.id)).toHaveCount(0);
  await expect(active(page)).toHaveValue(`personal:${testUser.id}`);
  expect(await left(book.id)).toBe(0);
  await page.goto('/finance/transactions');
  await expect(active(page)).toHaveValue(`personal:${testUser.id}`);
});

test('還有其他成員時說明要先做什麼，沒有刪除的按鈕', async ({ authedPage: page, book }) => {
  const other = await createE2ETestUser({ displayName: '小華' });
  try {
    await query("INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES ($1, $2, 'editor', 1)", [book.id, other.id]);
    await open(page, book.id);
    await expect(page.getByText('想刪除整本帳，要先移除其他成員')).toBeVisible();
    await expect(page.getByRole('button', { name: '刪除帳本' })).toHaveCount(0);
  } finally {
    await deleteE2ETestUser(other.id);
  }
});

test('登入太久時要先確認身分，沒有收到回應時不說已經刪除', async ({ authedPage: page, book, testUser }) => {
  await open(page, book.id);
  await page.getByRole('button', { name: '刪除帳本' }).click();
  await dialog(page).getByRole('textbox').fill(book.name);
  await page.route(`**/api/ledgers/${book.id}`, (route) => route.abort());
  await dialog(page).getByRole('button', { name: '永久刪除帳本' }).click();
  await expect(dialog(page).getByText('不確定刪除了沒有')).toBeVisible();
  await page.unroute(`**/api/ledgers/${book.id}`);

  await ageE2ELogins(testUser.id);
  await dialog(page).getByRole('button', { name: '永久刪除帳本' }).click();
  await expect(dialog(page).getByRole('alert')).toBeVisible();
  await expect(dialog(page).getByText('不確定刪除了沒有')).toHaveCount(0);
  expect(await left(book.id)).toBe(2);
});
