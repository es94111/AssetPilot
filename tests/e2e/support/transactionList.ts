// tests/e2e/support/transactionList.ts — 交易清單測試共用的網址、定位與轉帳資料
import { expect, type Page } from '@playwright/test';

export const LIST = '/finance/transactions';
/** 沒有任何條件時只看這個月，固定日期的測試資料要看全部日期。 */
export const ALL = `${LIST}?period=all`;
export const panel = (page: Page) => page.getByRole('complementary', { name: '交易明細' });
export const row = (page: Page, note: string) => page.locator('[data-tx]').filter({ hasText: note });

export async function addTransfer(page: Page, baseURL: string, note: string, data = {}) {
  const headers = { Origin: new URL(baseURL).origin };
  const accounts = await (await page.request.get('/api/accounts')).json() as { id: string; name: string }[];
  const ids: string[] = [];
  for (const name of ['甲戶', '乙戶']) {
    ids.push(accounts.find((account) => account.name === name)?.id
      ?? (await (await page.request.post('/api/accounts', { headers, data: { name, category: 'bank', currency: 'TWD', initialBalance: 0 } })).json()).id);
  }
  const created = await page.request.post('/api/transactions/transfer', { headers, data: { date: '2026-02-10', amount: 300, fromAccountId: ids[0], toAccountId: ids[1], note, ...data } });
  expect(created.ok(), await created.text()).toBeTruthy();
  const { transferOut, transferIn } = await created.json() as Record<'transferOut' | 'transferIn', { id: string }>;
  return { from: ids[0], to: ids[1], out: transferOut.id, into: transferIn.id };
}
