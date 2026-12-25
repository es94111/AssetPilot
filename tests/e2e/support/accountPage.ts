// tests/e2e/support/accountPage.ts — 帳戶頁測試共用的定位與資料
import type { Page } from '@playwright/test';
import { callApi } from './api';

export const PAGE = '/finance/accounts';
export const row = (page: Page, name: string) => page.locator('[data-account]').filter({ hasText: name }).getByRole('button');
export const group = (page: Page, name: string) => page.getByRole('region', { name, exact: true });
/** 電腦是右側面板，手機與平板是對話框。 */
export const panel = (page: Page) => page.getByRole('complementary', { name: '帳戶明細' });
export const sheet = (page: Page) => page.getByRole('dialog', { name: '帳戶明細' });
export const repay = (page: Page) => page.getByRole('dialog', { name: '信用卡還款' });

export interface AccountRow { id: string; name: string; balance: number; twdAccumulated: number; updatedAt: number; cycleEnd: string | null; cycleSpending: number | null; isActive: boolean; excludeFromTotal: boolean; statementClosingDay: number | null; initialBalance: number }
export const accounts = (page: Page) => callApi<AccountRow[]>(page, 'GET', '/api/accounts');
export const accountNamed = async (page: Page, name: string) => (await accounts(page)).find((account) => account.name === name)!;
export const newAccount = async (page: Page, name: string, more: object = {}) =>
  (await callApi<{ id: string }>(page, 'POST', '/api/accounts', { name, category: 'bank', currency: 'TWD', initialBalance: 0, ...more })).id;
/** 一個銀行和從它扣款的卡，debts 是每張卡欠多少。 */
export async function bankWithCards(page: Page, debts: Record<string, number>, balance = 50_000) {
  const bank = await newAccount(page, '薪轉戶', { initialBalance: balance });
  const cards: Record<string, string> = {};
  for (const [name, debt] of Object.entries(debts)) cards[name] = await newAccount(page, name, { category: 'credit_card', initialBalance: -debt, linkedBankId: bank, statementClosingDay: 12 });
  return { bank, cards };
}
