// tests/e2e/calendar.test.ts — 行事曆：每天花多少、預計的固定收支、選一天、記在那天
import type { Page } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { query } from './support/db';
import { test, expect } from './support/fixtures';
import { createE2ETransaction } from './support/testUser';

const NOW = new Date('2026-12-24T04:00:00Z'); // 臺北 2026-12-24 中午
const day = (page: Page, date: string) => page.locator(`[data-day="${date}"]`);
const panel = (page: Page) => page.getByRole('region', { name: /^\d+\/\d+ 週/ });

test('月曆從星期一開始，看得出哪天花多少、哪些是預計的', async ({ authedPage: page, testUser }, testInfo) => {
  // 瀏覽器凍結時間時，伺服器仍依實際日期產生固定收支，所以把預計項目放在未來月份。
  const actualNow = new Date();
  const monthStart = new Date(Date.UTC(actualNow.getUTCFullYear(), actualNow.getUTCMonth() + 2, 1));
  const dateFor = (day: number, monthOffset = 0) =>
    new Date(Date.UTC(monthStart.getUTCFullYear(), monthStart.getUTCMonth() + monthOffset, day)).toISOString().slice(0, 10);
  const shoppingDate = dateFor(5);
  const selectedToday = dateFor(24);
  const plannedDate = dateFor(28);
  const previousOccurrence = dateFor(28, -1);
  const firstMonday = dateFor(1 - (monthStart.getUTCDay() + 6) % 7);
  const plannedWeekday = '日一二三四五六'[new Date(plannedDate).getUTCDay()];
  await createE2ETransaction(testUser.id, { date: shoppingDate, amount: 1250, note: '家庭採買' });
  await createE2ETransaction(testUser.id, { date: selectedToday, amount: 70, note: '早餐' });
  await query(`INSERT INTO recurring (id, user_id, type, amount, currency, fx_rate, category_id, account_id, frequency, start_date, note, is_active, last_generated, needs_attention, updated_at)
    VALUES ($1, $2, 'expense', 1200, 'TWD', '1', '', '', 'monthly', $3, '健身房', 1, $3, 0, 1)`, [`${testUser.id}-r`, testUser.id, previousOccurrence]);
  await page.clock.setFixedTime(new Date(`${selectedToday}T04:00:00Z`));
  await page.goto('/finance/calendar');
  await expect(page.getByRole('heading', { name: '交易', level: 1 })).toBeVisible();
  await expect(page.locator('.cal-weekdays')).toHaveText('一二三四五六日');
  await expect(page.locator('[data-day]').first()).toHaveAttribute('data-day', firstMonday);
  await expect(page.getByTestId('calendar-summary')).toContainText('本月花了 1,320');
  await expect(page.getByTestId('calendar-summary')).toContainText('接下來還有 1 筆支出，預計 1,200');
  await expect(day(page, shoppingDate)).toHaveText(/−1,250/);
  await expect(day(page, plannedDate)).toHaveAccessibleName(`${monthStart.getUTCMonth() + 1}/28 週${plannedWeekday}，預計 1 筆固定收支 1,200`);
  // 今天是打開時就選好的。
  await expect(day(page, selectedToday)).toHaveAttribute('aria-pressed', 'true');
  await expect(panel(page)).toContainText('早餐');

  await day(page, plannedDate).click();
  await expect(page).toHaveURL(new RegExp(`day=${plannedDate}`));
  await expect(panel(page).getByRole('link', { name: /健身房/ })).toContainText('預計');
  await assertNoSeriousA11yViolations(page, testInfo, 'calendar');

  await day(page, shoppingDate).click();
  await panel(page).getByRole('link', { name: /家庭採買/ }).click();
  await expect(page).toHaveURL(new RegExp(`/finance/transactions\\?dateFrom=${shoppingDate}&dateTo=${shoppingDate}&tx=`));
  await page.goBack();
  await expect(day(page, shoppingDate)).toHaveAttribute('aria-pressed', 'true');
});

test('整個月曆只占一個 Tab，方向鍵換日子也能換月份', async ({ authedPage: page }) => {
  await page.clock.setFixedTime(NOW);
  await page.goto('/finance/calendar?day=2026-12-30');
  await expect(page.locator('[data-day][tabindex="0"]')).toHaveCount(1);
  await day(page, '2026-12-30').focus();
  await page.keyboard.press('ArrowRight');
  await expect(day(page, '2026-12-31')).toBeFocused();
  await page.keyboard.press('ArrowDown');
  await expect(day(page, '2027-01-07')).toBeFocused();
  await expect(page.getByRole('heading', { name: '2027 年 1 月' })).toBeVisible();
  await page.getByRole('button', { name: '今天', exact: true }).click();
  await expect(day(page, '2026-12-24')).toHaveAttribute('aria-pressed', 'true');
  await expect(page).not.toHaveURL(/day=/);
});

test('記在這天會帶那天的日期，存好後原地更新，月份與日子都留著', async ({ authedPage: page }) => {
  await page.clock.setFixedTime(NOW);
  await page.goto('/finance/calendar?day=2026-11-10');
  await panel(page).getByRole('button', { name: '記在這天' }).click();
  const dialog = page.getByRole('dialog', { name: '記一筆' });
  await expect(dialog.locator('#transaction-date')).toHaveValue('2026-11-10');
  await page.keyboard.press('Escape');
  await expect(dialog).toBeHidden();
  await expect(day(page, '2026-11-10')).toHaveAttribute('aria-pressed', 'true');
});

test('週檢視列出每天的項目；手機一天一列，都記在網址上', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { date: '2026-12-23', amount: 90, note: '蛋餅' });
  await page.clock.setFixedTime(NOW);
  await page.goto('/finance/calendar');
  await page.getByRole('radiogroup', { name: '行事曆檢視模式' }).getByText('週').click();
  await expect(page).toHaveURL(/view=week/);
  await expect(page.locator('[data-day]')).toHaveCount(7);
  await expect(day(page, '2026-12-23')).toContainText('蛋餅');
  await page.setViewportSize({ width: 390, height: 844 });
  await page.reload();
  await expect(day(page, '2026-12-23')).toContainText('蛋餅');
  expect((await day(page, '2026-12-23').boundingBox())!.width).toBeGreaterThan(280);
});

test('檢視者看得到內容，沒有記帳的按鈕', async ({ authedPage: page }) => {
  // 個人帳本在第一次讀這裡時才建立，要真的問伺服器，只改權限。
  await page.route('**/api/ledgers', async (route) => {
    const response = await route.fetch();
    await route.fulfill({ response, json: (await response.json()).map((ledger: object) => ({ ...ledger, role: 'viewer' })) });
  });
  await page.goto('/finance/calendar');
  await expect(panel(page)).toContainText('沒有項目');
  await expect(page.getByRole('button', { name: '記在這天' })).toHaveCount(0);
});
