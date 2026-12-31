// tests/e2e/consistency.test.ts — 網頁和 App 同一件事要用同一種說法、順序與正負號（審查 74 的對照表）
import type { Page } from '@playwright/test';
import { bankWithCards, repay } from './support/accountPage';
import { callApi, createSharedLedger } from './support/api';
import { query } from './support/db';
import { expect, test } from './support/fixtures';
import { createE2EExpenseCategory, createE2ETransaction } from './support/testUser';
import { form, newAccount } from './support/transactionForm';

const NOW = new Date('2026-12-24T04:00:00Z'); // 臺北 2026-12-24 中午
const PHONE = { width: 390, height: 844 };
const block = (page: Page, name: string) => page.getByRole('main').getByRole('region', { name, exact: true });

test('手機首頁也有總資產卡與走勢；信用卡欠款按進去直接記還款', async ({ authedPage: page }) => {
  await bankWithCards(page, { 回饋卡: 1200 });
  await page.setViewportSize(PHONE);
  await page.goto('/dashboard');
  const worth = block(page, '總資產');
  await expect(worth.getByText('NT$48,800')).toBeVisible();
  for (const name of ['現金與銀行', '投資', '信用卡欠款']) await expect(worth.getByText(name, { exact: true }).last()).toBeVisible();
  await expect(worth.getByText(/比上月底|下個月就能看到/)).toBeVisible();

  await worth.getByRole('button', { name: /信用卡欠款.*−1,200/ }).click();
  await repay(page).getByRole('button', { name: /^全部/ }).click();
  await repay(page).getByRole('button', { name: '存好還款' }).click();
  await expect(repay(page).getByRole('heading', { name: '還款記好了' })).toBeVisible();
  await repay(page).getByRole('button', { name: '完成' }).click();
  await expect(page).toHaveURL(/\/dashboard$/);
  // 還清之後沒有欠款，那一列就不能按。
  await expect(worth.getByRole('button', { name: /信用卡欠款/ })).toHaveCount(0);
  await expect(worth.getByText('NT$48,800')).toBeVisible();
});

test('接下來 7 天：支出有負號，同一天收入在前、支出由大到小', async ({ authedPage: page }) => {
  await page.route('**/api/home', async (route) => {
    const reply = await route.fetch(), home = await reply.json();
    const item = (title: string, type: string, amount: number) => ({ id: title, kind: 'recurring', date: '2026-12-27', daysAway: 3, title, type, amount, accountName: null });
    home.upcoming = { days: 7, expense: 13_200, income: 68_500, items: [item('電信費', 'expense', 1200), item('房租', 'expense', 12_000), item('薪水', 'income', 68_500)] };
    home.recent = [];
    await route.fulfill({ response: reply, json: home });
  });
  await page.goto('/dashboard');
  await expect(block(page, '接下來 7 天').getByText(/^[−+][\d,]+$/)).toHaveText(['+68,500', '−12,000', '−1,200']);
});

test('先記好的未來支出會超過預算：說預計超出，不寫「還能花」負數', async ({ authedPage: page }) => {
  await page.route('**/api/home', async (route) => {
    const reply = await route.fetch(), home = await reply.json();
    // 到 24 日花了 2,400，另外先記了 28 日的 7,000；預算 9,500，還有 500 固定支出沒扣。
    Object.assign(home, {
      yearMonth: '2026-12', current: true, daysInMonth: 31, daysLeft: 8, daily: Array(24).fill(100), expense: 9400, expenseAfterToday: 7000,
      budget: { total: 9500, fixedLeft: 500, left: -400, perDay: null },
    });
    await route.fulfill({ response: reply, json: home });
  });
  await page.goto('/dashboard');
  const main = page.getByRole('main');
  await expect(main.getByRole('heading', { name: '本月預計超出' })).toBeVisible();
  await expect(main.getByText('NT$400', { exact: true })).toBeVisible();
  // 航線上的標籤和主數字說同一件事。
  await expect(main.getByText('預計超出 400')).toBeVisible();
  await expect(main.getByText(/還能花/)).toHaveCount(0);
});

test('先記好的未來支出已經超過預算：圖上的標籤和主數字是同一個金額', async ({ authedPage: page }) => {
  await page.route('**/api/home', async (route) => {
    const reply = await route.fetch(), home = await reply.json();
    Object.assign(home, {
      yearMonth: '2026-12', current: true, daysInMonth: 31, daysLeft: 8, daily: Array(24).fill(100), expense: 9400, expenseAfterToday: 7000,
      budget: { total: 9000, fixedLeft: 500, left: -900, perDay: null },
    });
    await route.fulfill({ response: reply, json: home });
  });
  await page.goto('/dashboard');
  const main = page.getByRole('main');
  await expect(main.getByRole('heading', { name: '本月超出' })).toBeVisible();
  await expect(main.getByText('NT$400', { exact: true })).toBeVisible();
  await expect(main.getByText('超出 400', { exact: true })).toBeVisible();
  await expect(main.getByText('超出 900')).toHaveCount(0);
});

test('整本帳都沒有紀錄時，交易頁只有一張大卡；別的月份有紀錄就說這個月沒有', async ({ authedPage: page, testUser }) => {
  await page.clock.setFixedTime(NOW);
  await page.goto('/finance/transactions');
  const main = page.getByRole('main');
  await expect(main.getByText('先記一筆今天花的錢')).toBeVisible();
  await expect(main.getByRole('link', { name: '匯入以前的紀錄' })).toHaveAttribute('href', '/settings/export');
  await expect(main.getByRole('button', { name: '看 11 月' })).toHaveCount(0);

  await createE2ETransaction(testUser.id, { date: '2026-11-05', amount: 80, note: '上個月' });
  await page.reload();
  await expect(main.getByText('12 月還沒有交易')).toBeVisible();
  // 主要的按鈕是記一筆，看上個月是次要的。
  await expect(main.getByRole('region', { name: '12 月還沒有交易' }).getByRole('button')).toHaveText(['記一筆', '看 11 月']);
});

test('記一筆：最近常用的帳戶在前面，證券放最後；共用帳本寫出記到哪一本', async ({ authedPage: page }) => {
  await newAccount(page, '證券戶', { category: 'securities' });
  await newAccount(page, '很少用的');
  const often = await newAccount(page, '常用的');
  const today = new Date(Date.now() + 8 * 3_600_000).toISOString().slice(0, 10);
  const { id: category } = (await callApi<{ id: string; type: string; parentId: string | null }[]>(page, 'GET', '/api/categories')).find((item) => item.type === 'expense' && item.parentId)!;
  for (const amount of [50, 60]) await callApi(page, 'POST', '/api/transactions', { type: 'expense', date: today, amount, currency: 'TWD', accountId: often, categoryId: category, note: '' });
  await page.goto('/dashboard?action=add');
  const options = form(page).locator('#transaction-account option:not([value=""])');
  await expect(options.first()).toHaveText('常用的');
  await expect(options.last()).toHaveText('證券戶');
  await expect(form(page).locator('#transaction-account')).toHaveValue(often);
  await expect(page.getByTestId('to-ledger'), '個人帳本不用寫').toHaveCount(0);

  const ledger = await createSharedLedger(page, '我們家');
  try {
    await page.addInitScript((id) => window.localStorage.setItem('assetpilot.active-ledger-id', id), ledger.id);
    for (const size of [PHONE, { width: 1440, height: 900 }]) {
      // 手機的表單打開時會多放一筆瀏覽紀錄，關掉或視窗變寬時用 history.back() 收回，要一下子才做完。
      // 沒等它就換頁，兩個會撞在一起，回到沒有 ?action=add 的那一筆，表單就不會打開。
      await page.keyboard.press('Escape');
      await expect(form(page)).toHaveCount(0);
      await page.waitForFunction(() => !history.state?.uiSheet);
      await page.setViewportSize(size);
      await page.goto('/finance/reports?action=add');
      await expect(form(page).getByText('記到我們家')).toBeVisible();
    }
  } finally {
    await query('DELETE FROM financial_ledgers WHERE id = $1', [ledger.id]);
  }
});

test('報表結論說的子分類，在「其他」那一列看得到，按下去就展開', async ({ authedPage: page, testUser }) => {
  await page.clock.setFixedTime(NOW);
  const parent = await createE2EExpenseCategory(testUser.id, '其他');
  const gift = await createE2EExpenseCategory(testUser.id, 'E2E 紅包', parent), misc = await createE2EExpenseCategory(testUser.id, 'E2E 雜項', parent);
  const home = await createE2EExpenseCategory(testUser.id, 'E2E 房租');
  await createE2ETransaction(testUser.id, { date: '2026-11-03', amount: 1000, categoryId: home });
  await createE2ETransaction(testUser.id, { date: '2026-12-03', amount: 1100, categoryId: home });
  await createE2ETransaction(testUser.id, { date: '2026-12-04', amount: 900, categoryId: misc });
  await createE2ETransaction(testUser.id, { date: '2026-11-04', amount: 890, categoryId: misc });
  await createE2ETransaction(testUser.id, { date: '2026-12-05', amount: 700, categoryId: gift });
  await page.goto('/finance/reports');
  await expect(page.getByTestId('report-conclusion')).toContainText('主要是E2E 紅包');
  const other = block(page, '花在哪裡').getByRole('button', { name: /^其他/ });
  await expect(other).toContainText('E2E 紅包、E2E 雜項');
  await other.click();
  await expect(block(page, '花在哪裡').getByRole('link', { name: /E2E 紅包/ })).toBeVisible();
});

test('首頁、帳戶、年度月表的總資產叫同一個名字，帳戶種類也相同', async ({ authedPage: page }) => {
  await newAccount(page, '薪轉戶', { initialBalance: 5000 });
  await newAccount(page, '悠遊付', { category: 'virtual_wallet', initialBalance: 300 });
  await page.goto('/finance/info-board');
  const table = page.getByRole('table', { name: /每月資產與負債$/ });
  await expect(table.getByRole('row', { name: /^總資產(?!月)/ }).locator('td[data-now]')).toHaveText('5,300');
  await expect(table.getByRole('row', { name: /^資產，還沒扣欠款/ })).toBeVisible();
  await expect(table.getByRole('row', { name: /^電子錢包/ })).toBeVisible();
  await expect(table.getByRole('row', { name: /^銀行帳戶/ })).toBeVisible();
  await expect(page.getByText(/淨值|虛擬錢包/)).toHaveCount(0);
});

test('320 寬的月曆每一格至少 44 寬，金額寫完整', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { date: '2026-12-05', amount: 18_185, note: '房租' });
  await page.clock.setFixedTime(NOW);
  await page.setViewportSize({ width: 320, height: 640 });
  await page.goto('/finance/calendar');
  const day = page.locator('[data-day="2026-12-05"]');
  await expect(day.locator('.cal-sums')).toHaveText('−18,185');
  const box = (await day.boundingBox())!;
  expect(Math.min(box.width, box.height)).toBeGreaterThanOrEqual(44);
  const inside = await day.locator('.cal-sums b').evaluate((node) => { const at = node.getBoundingClientRect(), cell = node.closest('.cal-day')!.getBoundingClientRect(); return at.left >= cell.left && at.right <= cell.right; });
  expect(inside, '數字沒有超出格子').toBe(true);
  expect(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)).toBeLessThanOrEqual(0);
});
