// tests/e2e/review74.test.ts — 新介面從頭到尾用一遍：每一個測試證明一個問題，修好以前會失敗。
import type { Page } from '@playwright/test';
import { expect, test } from './support/fixtures';
import { createE2ETransaction, taipeiToday } from './support/testUser';

const NOW = new Date('2026-12-24T04:00:00Z'); // 臺北 2026-12-24 中午

async function setTotalBudget(page: Page, baseURL?: string, yearMonth = '2026-12') {
  const reply = await page.request.post('/api/budgets', { headers: { Origin: new URL(baseURL!).origin }, data: { yearMonth, categoryId: null, amount: 45000 } });
  expect(reply.ok(), await reply.text()).toBe(true);
}

test('高對比模式：預算的長條看得出花了多少', async ({ authedPage: page, testUser, baseURL }) => {
  await createE2ETransaction(testUser.id, { date: '2026-12-05', amount: 20000, note: '房租' });
  await page.clock.setFixedTime(NOW);
  await setTotalBudget(page, baseURL);
  await page.emulateMedia({ forcedColors: 'active' });
  await page.goto('/finance/budget');
  const bar = page.getByRole('progressbar').first();
  await expect(bar).toBeVisible();
  const colors = await bar.evaluate((node) => {
    const of = (selector: string) => getComputedStyle(node.querySelector(selector)!);
    return { page: getComputedStyle(document.body).backgroundColor, fill: of('.ui-progress-fill').backgroundColor, border: of('.ui-progress-fill').borderTopWidth };
  });
  expect(colors.fill, '填滿的部分和背景同一個顏色，看不見').not.toBe(colors.page);
});

test('320 寬的月曆：花最多的那幾天也要看得到金額', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { date: '2026-12-05', amount: 663, note: '晚餐' });
  await createE2ETransaction(testUser.id, { date: '2026-12-09', amount: 2823, note: '家電' });
  await page.clock.setFixedTime(NOW);
  await page.setViewportSize({ width: 320, height: 640 });
  await page.goto('/finance/calendar');
  await expect(page.locator('[data-day="2026-12-05"] .cal-sums')).toHaveText('−663');
  await expect(page.locator('[data-day="2026-12-09"] .cal-sums')).not.toBeEmpty();
});

test('首頁的大字，電腦和手機要叫同一個名字', async ({ authedPage: page, testUser, baseURL }) => {
  const date = taipeiToday(), month = date.slice(0, 7);
  const label = `${Number(month.slice(5))} 月還能花`;
  await createE2ETransaction(testUser.id, { date, amount: 663, note: '晚餐' });
  await setTotalBudget(page, baseURL, month);
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto('/dashboard');
  await expect(page.getByText(label, { exact: true }).first()).toBeVisible();
  await page.setViewportSize({ width: 1440, height: 900 });
  await expect(page.getByText(label, { exact: true }).first()).toBeVisible();
});

test('大螢幕換頁時，「記一筆」要留在同一個位置', async ({ authedPage: page }) => {
  await page.setViewportSize({ width: 1920, height: 1080 });
  const edge = async (path: string) => {
    await page.goto(path);
    const button = page.getByRole('banner').getByRole('button', { name: /^記一筆/ }).or(page.getByRole('button', { name: /^記一筆/ })).first();
    await expect(button).toBeVisible();
    const box = (await button.boundingBox())!;
    return Math.round(box.x + box.width);
  };
  const home = await edge('/dashboard');
  expect(await edge('/finance/transactions'), '從首頁換到交易，按鈕跳走了').toBe(home);
});

test('用 Alt+N 打開記一筆又關掉，焦點不能跑到「上個月」', async ({ authedPage: page }) => {
  await page.goto('/dashboard');
  await page.waitForLoadState('networkidle');
  await page.keyboard.press('Alt+n');
  await expect(page.getByRole('dialog', { name: '記一筆' })).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(page.getByRole('dialog', { name: '記一筆' })).toHaveCount(0);
  await expect(page.getByRole('button', { name: '上個月' })).not.toBeFocused();
});

test('交易頁的標題層級不能跳號', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { date: '2026-12-24', amount: 55, note: '早餐' });
  await page.clock.setFixedTime(NOW);
  await page.goto('/finance/transactions');
  await expect(page.getByRole('heading', { name: /12\/24/ })).toBeVisible();
  const levels = await page.locator('main').evaluate((main) => [...main.querySelectorAll('h1,h2,h3,h4')].filter((node) => node.checkVisibility()).map((node) => Number(node.tagName[1])));
  for (const [i, level] of levels.entries()) if (i) expect(level - levels[i - 1], `標題順序是 ${levels.join('、')}`).toBeLessThanOrEqual(1);
});

test('檢視者看空的投資和目標：不能教他做他不能做的事', async ({ authedPage: page }) => {
  await page.route('**/api/ledgers', async (route) => {
    if (route.request().method() !== 'GET') return route.fallback();
    const reply = await route.fetch();
    const rows = await reply.json() as { role: string }[];
    return route.fulfill({ response: reply, json: rows.map((row) => ({ ...row, role: 'viewer' })) });
  });
  await page.goto('/finance/goals');
  await expect(page.getByText('還沒有存錢目標')).toBeVisible();
  await expect(page.getByText('寫下想存多少')).toHaveCount(0);
  await page.goto('/stocks/portfolio');
  await expect(page.getByText('還沒有股票').first()).toBeVisible();
  await expect(page.getByText('記下買進，就能看到市值和損益')).toHaveCount(0);
  await page.unrouteAll({ behavior: 'ignoreErrors' });
});
