// tests/e2e/start-cards.test.ts — 首頁的引導卡：記第一筆、起步清單、好久不見。要放哪一張的規則在 server/internal/dashboard/start_test.go。
import type { Page } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { callApi, createSharedLedger } from './support/api';
import { query } from './support/db';
import { expect, test } from './support/fixtures';
import { settled } from './support/motion';
import { createE2ETransaction } from './support/testUser';
import { forceTheme } from './support/theme';

const card = (page: Page) => page.locator('[data-home-start]');
const film = (page: Page) => page.locator('[data-start-art]');
const step = (page: Page, name: string) => card(page).getByRole('button', { name });
const home = (page: Page) => callApi<any>(page, 'GET', '/api/home');
/**
 * 超出卡片右緣或整頁的東西。卡片會把超出的切掉，scrollWidth 量不到，要看裡面每一個。
 * 小圖不算：天空跟著瀏覽器的時間換，清晨和黃昏的光暈本來就畫到圖外面再裁掉。
 */
const clipped = (page: Page) => card(page).evaluate((el) => {
  const right = Math.min(el.getBoundingClientRect().right, window.innerWidth) + 1;
  return [...el.querySelectorAll('h2, h3, p, span, input, a, button')].filter((item) => !item.closest('[data-start-art]') && item.getBoundingClientRect().right > right).map((item) => item.textContent || item.tagName);
});
/** 記過帳的人，帳號建立很久了。 */
const veteran = (id: string) => query("UPDATE users SET created_at = '2026-01-01' WHERE id = $1", [id]);
const daysAgo = async (page: Page, days: number) => new Date(Date.parse((await home(page)).today) - days * 86_400_000).toISOString().slice(0, 10);

test('新帳號：一打開就看得到記第一筆，取消了還在，記好以後換成清單，四件做完就收起來', async ({ authedPage: page, testUser }) => {
  await page.setViewportSize({ width: 375, height: 667 });
  await page.goto('/dashboard');
  await expect(card(page)).toHaveAttribute('data-home-start', 'start');
  await settled(page);
  // 不用捲動，主要按鈕整顆都在底部導覽上面。
  const add = card(page).getByRole('button', { name: '記第一筆' });
  await expect(add).toBeInViewport({ ratio: 1 });
  expect(await add.evaluate((el) => { const { left, top, width, height } = el.getBoundingClientRect(); return el.contains(document.elementFromPoint(left + width / 2, top + height - 2)); })).toBe(true);
  await add.click();
  const amount = page.locator('#transaction-amount');
  await expect(amount).toBeVisible();
  await page.getByRole('dialog').getByRole('button', { name: '關閉' }).click();
  await expect(amount).toHaveCount(0);
  await expect(card(page)).toHaveAttribute('data-home-start', 'start');

  await callApi(page, 'POST', '/api/transactions', { type: 'expense', amount: 120, date: (await home(page)).today, note: '排骨便當', accountId: (await callApi<{ id: string }[]>(page, 'GET', '/api/accounts'))[0].id });
  await page.evaluate(() => window.dispatchEvent(new Event('online')));
  await expect(card(page)).toHaveAttribute('data-home-start', 'list');
  // 剛記好的那一筆演出來，用的是自己的內容。
  await expect(film(page)).toHaveAttribute('data-start-art', 'recorded');
  await expect(film(page)).toContainText('排骨便當');
  await expect(film(page)).toContainText('−120');
  await expect(card(page).getByRole('listitem')).toHaveCount(4);
  await expect(step(page, '這個月想花多少？')).toHaveAttribute('aria-expanded', 'true');

  // 預算：不填或填 0 會說明，存好以後大標換成還能花，下一件自己打開。
  await card(page).getByRole('button', { name: '存好' }).click();
  await expect(card(page).getByText('請填一個數字。')).toBeVisible();
  await card(page).getByLabel('總預算').fill('20000');
  await card(page).getByRole('button', { name: '存好' }).click();
  await expect(film(page)).toHaveAttribute('data-start-art', 'budget');
  await expect(page.locator('[data-home-hero]')).toContainText('19,880');
  await expect(card(page).getByText(/月還能花 19,880/)).toBeVisible();
  await expect(step(page, '現在有多少錢？')).toHaveAttribute('aria-expanded', 'true');
  await expect(step(page, '現在有多少錢？')).toBeFocused();
  // 預算不會自己延續。月底才設的，下個月也要有。
  const { yearMonth, daysLeft } = await home(page);
  const months = await query<{ year_month: string }>('SELECT year_month FROM budgets WHERE user_id = $1 ORDER BY year_month', [testUser.id]);
  expect(months[0].year_month).toBe(yearMonth);
  expect(months).toHaveLength(daysLeft > 5 ? 1 : 2);

  // 餘額：填現在有多少，記過的 120 元不用自己加回去。
  await card(page).getByLabel('現金').fill('5000');
  await card(page).getByRole('button', { name: '存好' }).click();
  await expect(film(page)).toHaveAttribute('data-start-art', 'balance');
  await expect(card(page).getByText('總資產 5,000')).toBeVisible();
  expect((await home(page)).netWorth.total).toBe(5000);

  // 固定收支在另一頁設。回來時才發現剛做完。
  await card(page).getByRole('link', { name: '新增固定收支' }).click();
  await expect(page).toHaveURL(/\/finance\/recurring$/);
  await query("INSERT INTO recurring (id, user_id, type, amount, frequency, start_date) VALUES ($1, $1, 'expense', 9000, 'monthly', '2027-01-05')", [testUser.id]);
  await page.getByRole('navigation').getByRole('link', { name: '首頁' }).first().click();
  await expect(card(page)).toHaveAttribute('data-home-start', 'done');
  await expect(card(page).getByRole('heading', { name: '首頁準備好了' })).toBeVisible();
  await card(page).getByRole('button', { name: '知道了' }).click();
  await expect(card(page)).toHaveCount(0);
  await page.reload();
  await expect(page.locator('[data-home="ready"]')).toBeVisible();
  await expect(card(page)).toHaveCount(0);
});

test('清單可以先收起來，按復原會回來；收好以後重新整理也不再出現，存不進去就放回來', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { amount: 50, date: (await home(page)).today });
  await page.goto('/dashboard');
  await expect(card(page)).toHaveAttribute('data-home-start', 'list');
  const hide = card(page).getByRole('button', { name: '收起來' });
  await page.route('**/api/user/settings/start', (route) => route.fulfill({ status: 503, json: {} }));
  await hide.click();
  await expect(page.getByText('沒有收好，下次打開還會看到。')).toBeVisible();
  await expect(card(page)).toBeVisible();
  await page.unroute('**/api/user/settings/start');
  await page.waitForTimeout(700); // 緊接著按同一個地方會當成連按兩下
  await hide.click();
  await expect(card(page)).toHaveCount(0);
  // 按復原時剛好連不上：說沒有放回來，可以再試一次。
  await page.route('**/api/user/settings/start', (route) => route.fulfill({ status: 503, json: {} }));
  await page.getByRole('button', { name: '復原' }).click();
  await expect(page.getByText('沒有放回來。')).toBeVisible();
  await expect(card(page)).toHaveCount(0);
  await page.unroute('**/api/user/settings/start');
  await page.getByRole('button', { name: '再試一次' }).click();
  await expect(card(page)).toBeVisible();
  await hide.click();
  await expect(card(page)).toHaveCount(0);
  await expect.poll(async () => (await home(page)).start).toBeNull();
  await page.reload();
  await expect(page.locator('[data-home="ready"]')).toBeVisible();
  await expect(card(page)).toHaveCount(0);
});

test('收起來以後首頁重讀過，按復原照樣回來；用鍵盤收起來，焦點留在內容裡', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { amount: 50, date: (await home(page)).today });
  await page.goto('/dashboard');
  await card(page).getByRole('button', { name: '收起來' }).press('Enter');
  await expect(card(page)).toHaveCount(0);
  await expect(page.locator('#main-content')).toBeFocused();
  const read = page.waitForResponse((response) => response.url().includes('/api/home'));
  await page.evaluate(() => window.dispatchEvent(new Event('online')));
  await read;
  await page.getByRole('button', { name: '復原' }).click();
  await expect(card(page)).toBeVisible();
});

test('月底設預算：下個月沒存到就不算做完；別的裝置剛設好這個月，照它的並說一聲', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { amount: 50, date: (await home(page)).today });
  const { yearMonth } = await home(page), [year, month] = yearMonth.split('-').map(Number);
  const nextMonth = month === 12 ? `${year + 1}-01` : `${year}-${String(month + 1).padStart(2, '0')}`;
  await page.route('**/api/home*', async (route) => {
    const response = await route.fetch();
    await route.fulfill({ response, json: { ...await response.json(), daysLeft: 2 } });
  });
  await page.route('**/api/budgets', async (route) => (route.request().method() === 'POST' && route.request().postDataJSON().yearMonth === nextMonth ? route.abort() : route.fallback()));
  await page.goto('/dashboard');
  await card(page).getByLabel('總預算').fill('20000');
  await card(page).getByRole('button', { name: '存好' }).click();
  await expect(card(page).getByRole('alert')).toBeVisible();
  await settled(page);
  await expect(step(page, '這個月想花多少？')).toHaveAttribute('aria-expanded', 'true');
  expect(await query('SELECT year_month FROM budgets WHERE user_id = $1', [testUser.id])).toEqual([]);

  await page.unroute('**/api/budgets');
  await page.route(`**/api/budgets?yearMonth=${yearMonth}`, async (route) => {
    await query('INSERT INTO budgets (id, user_id, amount, year_month) VALUES ($1, $1, 30000, $2) ON CONFLICT DO NOTHING', [testUser.id, yearMonth]);
    await route.continue();
  });
  await card(page).getByRole('button', { name: '再試一次' }).click();
  await expect(page.getByText('別的裝置剛設了 30,000，沒有再改。')).toBeVisible();
  await expect(card(page).getByText(/月還能花 29,950/)).toBeVisible();
  expect(await query('SELECT year_month, amount::int AS amount FROM budgets WHERE user_id = $1 ORDER BY 1', [testUser.id])).toEqual([{ year_month: yearMonth, amount: 30000 }, { year_month: nextMonth, amount: 20000 }]);
});

test('隱藏金額時，小圖和文字都看不到數字；編輯首頁時不放引導卡', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { amount: 98765, date: (await home(page)).today });
  await page.goto('/dashboard');
  await page.getByRole('banner').getByRole('button', { name: '隱藏金額' }).click();
  const again = () => page.evaluate(() => window.dispatchEvent(new Event('online')));
  await query('INSERT INTO budgets (id, user_id, amount, year_month) VALUES ($1, $1, 123456, $2)', [testUser.id, (await home(page)).yearMonth]);
  await again();
  await expect(film(page)).toHaveAttribute('data-start-art', 'budget');
  expect(await card(page).evaluate((el) => el.textContent)).not.toMatch(/\d{2},\d{3}|98765|123456|24691/);
  await query('UPDATE accounts SET initial_balance = 543210 WHERE user_id = $1', [testUser.id]);
  await again();
  await expect(film(page)).toHaveAttribute('data-start-art', 'balance');
  expect(await card(page).evaluate((el) => el.textContent)).not.toMatch(/\d{2},\d{3}|543210|444445/);
  await page.getByRole('button', { name: '編輯首頁' }).click();
  await expect(card(page)).toHaveCount(0);
});

test('從引導卡打開使用教學再關掉，焦點回到原本的按鈕', async ({ authedPage: page }) => {
  await page.goto('/dashboard');
  const open = card(page).getByRole('button', { name: '使用教學' });
  await open.press('Enter');
  await expect(page.getByRole('heading', { name: '教學目錄' })).toBeFocused();
  await page.keyboard.press('Escape');
  await expect(page.getByRole('dialog')).toHaveCount(0);
  await expect(open).toBeFocused();
});

test('存到一半斷線：說清楚還沒存，內容都留著，連上後再按一次', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { amount: 50, date: (await home(page)).today });
  await page.goto('/dashboard');
  const field = card(page).getByLabel('總預算');
  await field.fill('9000');
  await page.route('**/api/budgets**', (route) => route.abort());
  await card(page).getByRole('button', { name: '存好' }).click();
  await expect(card(page).getByRole('alert')).toBeVisible();
  await expect(field).toHaveValue('9,000');
  await page.unroute('**/api/budgets**');
  await card(page).getByRole('button', { name: '再試一次' }).click();
  await expect(card(page).getByText(/月還能花 8,950/)).toBeVisible();
});

test('現在有多少錢可以填 0；剛好等於記過的收支時也算填過了，下次不再問', async ({ authedPage: page, testUser }) => {
  const today = (await home(page)).today, balance = () => step(page, '現在有多少錢？');
  await createE2ETransaction(testUser.id, { type: 'income', amount: 40000, date: today });
  await query('UPDATE transactions SET account_id = (SELECT id FROM accounts WHERE user_id = $1) WHERE user_id = $1', [testUser.id]);
  const fill = async (label: string, amount: string) => {
    await settled(page); // 上一件收好了，畫面上才只有一顆「存好」
    await card(page).getByLabel(label).fill(amount);
    await card(page).getByRole('button', { name: '存好' }).click();
  };
  await page.goto('/dashboard');
  // 預算是 0 沒有意義，說的是原因，不是「請填一個數字」。
  await fill('總預算', '0');
  await expect(card(page).getByText('金額要大於 0')).toBeVisible();

  await balance().click();
  await fill('現金', '40000');
  await expect(card(page).getByText('總資產 40,000')).toBeVisible();
  expect(await query('SELECT initial_balance::int AS opening FROM accounts WHERE user_id = $1', [testUser.id])).toEqual([{ opening: 0 }]);
  await page.reload();
  await expect(card(page).getByText('總資產 40,000')).toBeVisible();
  await expect(balance()).toHaveCount(0);

  // 記過 40,000，現在卻一毛都沒有。
  await query("UPDATE user_settings SET dashboard_layout = '{}' WHERE user_id = $1", [testUser.id]);
  await page.reload();
  await balance().click();
  await fill('現金', '0');
  await expect(card(page).getByText('總資產 0')).toBeVisible();
  expect(await query('SELECT initial_balance::int AS opening FROM accounts WHERE user_id = $1', [testUser.id])).toEqual([{ opening: -40000 }]);
});

test('讀餘額到送出之間，帳戶被別的裝置改過：重算以後再存，總資產還是剛好是填的數字', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { amount: 50, date: (await home(page)).today });
  await page.goto('/dashboard');
  await step(page, '現在有多少錢？').click();
  const [cash] = await callApi<{ id: string }[]>(page, 'GET', '/api/accounts');
  let raced = false;
  await page.route(`**/api/accounts/${cash.id}`, async (route) => {
    if (route.request().method() === 'PUT' && !raced) {
      raced = true;
      await query('UPDATE accounts SET initial_balance = 700, updated_at = updated_at + 1 WHERE id = $1', [cash.id]);
    }
    await route.continue();
  });
  await settled(page); // 上一件收好了，畫面上才只有一顆「存好」
  await card(page).getByLabel('現金').fill('3000');
  await card(page).getByRole('button', { name: '存好' }).click();
  await expect(card(page).getByText('總資產 3,000')).toBeVisible();
  expect(raced).toBe(true);
});

test('很久沒記帳：說上次記到哪一天，可以直接記今天的、看上次的紀錄，關掉就不再出現', async ({ authedPage: page, testUser }) => {
  await veteran(testUser.id);
  const last = await daysAgo(page, 41), [, month, day] = last.split('-').map(Number);
  await createE2ETransaction(testUser.id, { amount: 50, date: last });
  await page.goto('/dashboard');
  await expect(card(page)).toHaveAttribute('data-home-start', 'back');
  await expect(card(page).getByRole('heading')).toContainText(`${month} 月 ${day} 日`);
  await expect(film(page)).toContainText(`${month} 月 ${day} 日`);
  // 不當成新手：主視覺和模組都在。
  await expect(page.locator('[data-home-hero]')).toContainText('這個月還沒有紀錄');
  await expect(page.locator('[data-home-module="recent"]')).toBeVisible();
  await card(page).getByRole('link', { name: '看上次的紀錄' }).click();
  await expect(page).toHaveURL(new RegExp(`month=${last.slice(0, 7)}`));
  await expect(page.locator('[data-home="ready"]')).toBeVisible();
  await expect(card(page)).toHaveCount(0); // 看過去的月份時不放
  await page.goBack();
  await card(page).getByRole('button', { name: '記今天的' }).click();
  await expect(page.locator('#transaction-amount')).toBeVisible();
  await page.keyboard.press('Escape');
  await card(page).getByRole('button', { name: '關閉' }).click();
  await expect(card(page)).toHaveCount(0);
  await expect.poll(async () => (await home(page)).start).toBeNull();
  await page.reload();
  await expect(page.locator('[data-home="ready"]')).toBeVisible();
  await expect(card(page)).toHaveCount(0);
});

test('還沒有人記帳的共用帳本：能記帳的人看得到怎麼開始，只能看的人不叫他記帳', async ({ authedPage: page, testUser }) => {
  const ledger = await createSharedLedger(page, '我們家');
  try {
    await page.addInitScript((id) => window.localStorage.setItem('assetpilot.active-ledger-id', id), ledger.id);
    await page.goto('/dashboard');
    const main = page.getByRole('main');
    await expect(main.getByText('還沒有人記帳')).toBeVisible();
    await expect(main.getByText('記下第一筆，大家都看得到。')).toBeVisible();
    await expect(card(page)).toHaveCount(0);
    await query("UPDATE ledger_members SET role = 'viewer' WHERE ledger_id = $1 AND user_id = $2", [ledger.id, testUser.id]);
    await page.reload();
    await expect(main.getByText('這本帳還沒有紀錄')).toBeVisible();
    await expect(main.getByText('有人記帳以後，這裡就會出現。')).toBeVisible();
    for (const name of ['記第一筆', '記一筆', '匯入以前的紀錄']) await expect(main.getByRole('button', { name, exact: true })).toHaveCount(0);
  } finally {
    await query('DELETE FROM financial_ledgers WHERE id = $1', [ledger.id]);
  }
});

test('小圖載不到時，卡片照樣能用', async ({ authedPage: page }) => {
  // 只擋小圖那一支：裡面有劇本的文字。
  await page.route('**/_next/static/chunks/**', async (route) => {
    const response = await route.fetch();
    if ((await response.text()).includes('打金額，點分類')) await route.abort();
    else await route.fulfill({ response });
  });
  await page.goto('/dashboard');
  await expect(card(page).getByRole('button', { name: '記第一筆' })).toBeVisible();
  await expect(film(page)).toHaveCount(0);
});

for (const theme of ['light', 'dark'] as const) {
  test(`每一張卡片都看得清楚，字放大兩倍也不會超出去 ${theme}`, async ({ authedPage: page, testUser }, info) => {
    await forceTheme(page, theme);
    await page.emulateMedia({ reducedMotion: 'reduce' });
    const today = (await home(page)).today;
    const look = async (name: string) => {
      await page.goto('/dashboard');
      await expect(card(page)).toHaveAttribute('data-home-start', name);
      await expect(film(page).locator('svg').last()).toBeVisible();
      // 減少動態時直接停在最後。
      expect(await film(page).evaluate((el) => el.getAnimations({ subtree: true }).length)).toBe(0);
      await assertNoSeriousA11yViolations(page, info, `start-${name}-${theme}`);
      for (const [width, scale] of [[1440, '100%'], [390, '100%'], [320, '100%'], [320, '200%']] as const) {
        await page.setViewportSize({ width, height: 900 });
        await page.evaluate((size) => { document.documentElement.style.fontSize = size; }, scale);
        await expect.poll(() => clipped(page), `${name} ${width} ${scale}`).toEqual([]);
        for (const other of name === 'list' ? ['現在有多少錢？', '每個月固定要付什麼？', '這個月想花多少？'] : []) {
          await step(page, other).click();
          await settled(page);
          expect(await clipped(page), `${other} ${width} ${scale}`).toEqual([]);
        }
      }
    };
    await look('start');
    await createE2ETransaction(testUser.id, { amount: 50, date: today });
    await look('list');
    await query("INSERT INTO budgets (id, user_id, amount, year_month) VALUES ($1, $1, 20000, $2)", [testUser.id, today.slice(0, 7)]);
    await query('UPDATE accounts SET initial_balance = 5000 WHERE user_id = $1', [testUser.id]);
    await query("INSERT INTO recurring (id, user_id, type, amount, frequency, start_date) VALUES ($1, $1, 'expense', 9000, 'monthly', '2027-01-05')", [testUser.id]);
    await look('done');
    await veteran(testUser.id);
    await query('UPDATE transactions SET date = $2 WHERE user_id = $1', [testUser.id, await daysAgo(page, 400)]);
    await look('back');
  });
}
