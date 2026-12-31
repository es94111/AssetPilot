// tests/e2e/data-motion.test.ts — 動作有沒有幫上忙：多一筆看得出是哪一筆、減少動態、隱藏金額、金額不跑中間值、換月份不閃。
// 換頁、面板與深淺色在 motion.test.ts。
import type { Page } from '@playwright/test';
import { test, expect } from './support/fixtures';
import { newAccount, row as accountRow } from './support/accountPage';
import { forget, played, recordMotion } from './support/motion';
import { createE2ETransaction } from './support/testUser';
import { amount, form, openHere, pickAnyCategory, saveButton } from './support/transactionForm';

const today = (page: Page) => page.evaluate(() => new Date().toLocaleDateString('en-CA', { timeZone: 'Asia/Taipei' }));

async function record(page: Page, value: string) {
  await openHere(page);
  await amount(page).fill(value);
  await pickAnyCategory(form(page));
  await saveButton(form(page)).click();
  await expect(form(page)).toHaveCount(0);
}

async function openList(page: Page, userId: string) {
  await recordMotion(page);
  await page.goto('/finance/transactions');
  for (const note of ['動態甲', '動態乙', '動態丙']) await createE2ETransaction(userId, { type: 'expense', amount: 100, date: await today(page), note });
  await page.reload();
  await expect(page.locator('[data-tx]')).toHaveCount(3);
}

test('記一筆：新的那一列亮一下，其他列讓開；第一次打開和換篩選都不動', async ({ authedPage: page, testUser }) => {
  await openList(page, testUser.id);
  expect(await played(page, 'move')).toEqual([]);
  expect(await played(page, 'glow')).toEqual([]);

  await record(page, '321');
  await expect(page.locator('[data-tx]')).toHaveCount(4);
  const added = await page.locator('[data-tx]').filter({ hasText: '321' }).getAttribute('data-tx');
  await expect.poll(async () => (await played(page, 'glow')).map(({ row }) => row).filter(Boolean)).toEqual([added]);
  const moves = await played(page, 'move');
  expect(moves.filter(({ row }) => row === added)).toEqual([]);
  expect(moves.every(({ duration }) => duration === 200)).toBe(true); // 正式版的 CSS 會把 200ms 縮寫成 .2s，讀錯就變成 0.2 毫秒

  await forget(page);
  await page.getByRole('searchbox', { name: /店名/ }).fill('動態甲');
  await expect(page.locator('[data-tx]')).toHaveCount(1);
  expect(await played(page, 'move')).toEqual([]);
});

test('減少動態：不滑動，只標出新的那一列', async ({ authedPage: page, testUser }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await openList(page, testUser.id);
  await record(page, '321');
  await expect(page.locator('[data-tx]')).toHaveCount(4);
  await expect.poll(async () => (await played(page, 'glow')).length).toBeGreaterThan(0);
  expect(await played(page, 'move')).toEqual([]);
  expect(await played(page, 'slide')).toEqual([]);
});

test('隱藏金額：按下去馬上看不到，之後記帳也不會亮出剛才有變動', async ({ authedPage: page, testUser }) => {
  await openList(page, testUser.id);
  await page.getByRole('button', { name: '隱藏金額' }).click();
  // 下一格就要是點點，不能有淡出中的舊數字。
  const digits = await page.evaluate(() => new Promise<string[]>((resolve) => requestAnimationFrame(() => resolve([...document.querySelectorAll('.tx-summary dd, .tx-c-amount')].map((el) => el.textContent ?? '').filter((text) => /\d/.test(text))))));
  expect(digits).toEqual([]);
  await forget(page);
  await record(page, '321');
  await expect(page.locator('[data-tx]')).toHaveCount(4);
  expect((await played(page, 'glow')).filter(({ row }) => !row)).toEqual([]);
});

test('金額直接換成新的，不會出現中間的數字', async ({ authedPage: page, testUser }) => {
  await openList(page, testUser.id);
  await page.evaluate(() => {
    const seen = new Set<string>(), box = document.querySelector('.tx-summary dl')!;
    (window as Window & { seen?: Set<string> }).seen = seen;
    const note = () => seen.add(box.querySelector('dd')!.textContent!);
    note();
    new MutationObserver(note).observe(box, { subtree: true, childList: true, characterData: true });
  });
  await record(page, '321');
  await expect(page.locator('.tx-summary dd').first()).toHaveText('−621');
  expect(await page.evaluate(() => [...(window as Window & { seen?: Set<string> }).seen!])).toEqual(['−300', '−621']);
});

test('餘額走勢比較晚讀到，進場動畫照樣播完', async ({ authedPage: page }) => {
  await page.goto('/finance/accounts');
  const id = await newAccount(page, '薪轉戶', { initialBalance: 50_000 });
  await page.route(`**/api/accounts/${id}/history?*`, async (route) => {
    await new Promise((resolve) => setTimeout(resolve, 700));
    await route.fulfill({ json: { currency: 'TWD', points: [{ date: '2026-10-31', balance: 30_000, balanceTwd: 30_000 }, { date: '2026-11-30', balance: 42_000, balanceTwd: 42_000 }, { date: '2026-12-31', balance: 50_000, balanceTwd: 50_000 }] } });
  });
  await page.reload();
  await page.evaluate(() => {
    const seen: string[] = [];
    (window as Window & { reveal?: string[] }).reveal = seen;
    for (const type of ['animationstart', 'animationend', 'animationcancel'] as const) document.addEventListener(type, (event) => { if (event.animationName.includes('reveal')) seen.push(type); });
  });
  await accountRow(page, '薪轉戶').click();
  await expect(page.locator('[data-account-trend="ready"]')).toBeVisible();
  await expect.poll(() => page.evaluate(() => (window as Window & { reveal?: string[] }).reveal)).toEqual(['animationstart', 'animationend']);
});

test('首頁換月份：300 毫秒內讀完就直接換，不閃空白；更久才換成灰塊', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 250, date: '2026-11-10', note: '便當' });
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 480, date: '2026-12-10', note: '火鍋' });
  let release = () => {};
  await page.route(/\/api\/home\?yearMonth=2026-(?:11|10)$/, async (route) => { await new Promise<void>((resolve) => { release = resolve; }); await route.continue(); });
  await page.clock.install(); // 時間由測試控制，機器再慢結果都一樣
  await page.goto('/dashboard?month=2026-12');
  const main = page.getByRole('main');
  await expect(main).toContainText('480');
  await page.evaluate(() => {
    const state = { blank: 0 }, box = document.querySelector('main')!;
    (window as Window & { flash?: typeof state }).flash = state;
    // 月份本身有數字，所以認金額：隨時都要有這個月或上個月的支出。
    new MutationObserver(() => { if (!/480|250/.test(box.textContent!)) state.blank += 1; }).observe(box, { subtree: true, childList: true, characterData: true });
  });
  await page.clock.pauseAt(Date.now() + 60_000);
  const asked = page.waitForRequest(/yearMonth=2026-11/);
  await page.getByRole('button', { name: '上個月' }).first().click();
  await asked;
  await page.clock.runFor(250);
  await expect(main).toContainText('480');
  release();
  await expect(main).toContainText('250');
  expect(await page.evaluate(() => (window as Window & { flash?: { blank: number } }).flash!.blank)).toBe(0);

  const slow = page.waitForRequest(/yearMonth=2026-10/);
  await page.getByRole('button', { name: '上個月' }).first().click();
  await slow;
  await page.clock.runFor(350);
  await expect(main).not.toContainText('250');
  release();
});

test.describe('手機首頁換月份', () => {
  test.use({ viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true });

  test('資料還沒讀回來就連按「上個月」，每一下都算', async ({ authedPage: page }) => {
    await page.route('**/api/home?yearMonth=*', async (route) => { await new Promise((resolve) => setTimeout(resolve, 280)); await route.continue(); });
    await page.goto('/dashboard');
    await expect(page.locator('[data-home="ready"]')).toBeVisible();
    const arrow = (await page.getByRole('button', { name: '上個月' }).first().boundingBox())!;
    for (let i = 0; i < 5; i += 1) {
      await page.touchscreen.tap(arrow.x + arrow.width / 2, arrow.y + arrow.height / 2);
      await page.waitForTimeout(150);
    }
    const now = await today(page), back = new Date(Date.UTC(Number(now.slice(0, 4)), Number(now.slice(5, 7)) - 1 - 5, 1)).toISOString().slice(0, 7);
    await expect(page).toHaveURL(new RegExp(`month=${back}$`));
  });

  test('等資料時，上一個月的內容淡掉而且按不到，月份箭頭照樣能按', async ({ authedPage: page, testUser }) => {
    await createE2ETransaction(testUser.id, { type: 'expense', amount: 250, date: await today(page), note: '便當' });
    let release = () => {};
    await page.route('**/api/home?yearMonth=*', async (route) => { await new Promise<void>((resolve) => { release = resolve; }); await route.continue(); });
    await page.clock.install();
    await page.goto('/dashboard');
    const hero = page.locator('[data-home-hero]');
    await expect(hero.locator('.ui-live')).toBeVisible();
    await page.clock.pauseAt(Date.now() + 60_000);
    await page.getByRole('button', { name: '上個月' }).first().tap();
    await expect(hero.locator('p[inert]')).toHaveCount(1);
    expect(await hero.evaluate((box) => [...box.querySelectorAll('a, button, [tabindex="0"]')].filter((el) => !el.closest('[inert]')).map((el) => el.getAttribute('aria-label') ?? el.textContent))).toEqual(['回到本月', '上個月', '下個月']);
    release();
    await expect(hero.locator('[inert]')).toHaveCount(0);
  });
});

test('支出與收入：選取的底從上一格滑過來', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 250, note: '便當' });
  await recordMotion(page);
  await page.goto('/dashboard');
  const switcher = page.getByRole('radiogroup', { name: '看支出或收入' }).or(page.locator('[data-home-module="spending"]').getByRole('radiogroup'));
  await switcher.first().locator('label').nth(1).click();
  await expect.poll(async () => (await played(page, 'slide')).map(({ duration }) => duration)).toEqual([150]);
});

test('大數字亮起來的底色跟著天空：淺色主題的晚上，天空是深的、字是白的', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 250, date: await today(page), note: '便當' });
  await page.goto('/dashboard');
  const big = page.locator('[data-home-hero] .ui-live').first();
  await expect(big).toBeVisible();
  // 首頁的時間以伺服器為準，不能靠瀏覽器的時鐘換天空，所以直接換。
  const freshUnder = (sky: string) => big.evaluate((node, name) => {
    node.closest<HTMLElement>('.shell-col')!.dataset.sky = name;
    return getComputedStyle(node).getPropertyValue('--fresh').trim();
  }, sky);
  for (const sky of ['dawn', 'day', 'dusk']) expect(await freshUnder(sky)).toBe('#dcecf8');
  expect(await freshUnder('night')).toBe('#21395a');
});

test('連續變動兩次，第二次照樣慢慢淡回原本的底色', async ({ authedPage: page, testUser }) => {
  await openList(page, testUser.id);
  await page.evaluate(() => {
    const ends: string[] = [], animate = Element.prototype.animate;
    (window as Window & { ends?: string[] }).ends = ends;
    Element.prototype.animate = function (frames, options) {
      if (typeof options === 'object' && options.id === 'glow' && this.matches('.ui-live')) ends.push(String((frames as Keyframe[]).at(-1)!.backgroundColor));
      return animate.call(this, frames, options);
    };
  });
  await record(page, '321');
  await page.getByRole('button', { name: '復原' }).click();
  await expect(page.locator('[data-tx]')).toHaveCount(3);
  await expect.poll(() => page.evaluate(() => (window as Window & { ends?: string[] }).ends!.length)).toBeGreaterThanOrEqual(2);
  expect(await page.evaluate(() => [...new Set((window as Window & { ends?: string[] }).ends)])).toEqual(['rgba(0, 0, 0, 0)']);
});

test('連續記帳：第二筆還在送出時按鈕是轉圈，不是打勾', async ({ authedPage: page, testUser }) => {
  await page.clock.install();
  await openList(page, testUser.id);
  await openHere(page);
  const save = saveButton(form(page));
  await amount(page).fill('100');
  await pickAnyCategory(form(page));
  await amount(page).press('Control+Enter');
  await expect(save.locator('.ui-done')).toBeVisible();
  await page.clock.pauseAt(await page.evaluate(() => Date.now() + 20)); // 停住時間，前一筆的勾才不會自己消失
  let release = () => {};
  await page.route('**/api/transactions', async (route) => { if (route.request().method() === 'POST') await new Promise<void>((resolve) => { release = resolve; }); await route.continue(); });
  await amount(page).fill('200');
  await pickAnyCategory(form(page));
  await expect(save.locator('.ui-done')).toBeVisible();
  await amount(page).press('Control+Enter');
  await expect(save.locator('.animate-spin')).toBeVisible();
  await expect(save.locator('.ui-done')).toHaveCount(0);
  release();
  await expect(save.locator('.ui-done')).toBeVisible();
});

test('320 寬、字級兩倍：首頁的大數字放得下，不會讓整頁可以左右捲', async ({ authedPage: page, testUser }) => {
  await page.setViewportSize({ width: 320, height: 720 });
  await createE2ETransaction(testUser.id, { type: 'income', amount: 1_234_567, date: await today(page), note: '獎金' });
  await page.goto('/dashboard');
  await expect(page.locator('[data-home-hero] .ui-live')).toBeVisible();
  await page.evaluate(() => { document.documentElement.style.fontSize = '200%'; });
  await expect.poll(() => page.locator('[data-home-hero]').evaluate((box) => { const edge = box.getBoundingClientRect().right; return Math.max(...[...box.querySelectorAll('.ui-live, h2, p')].map((el) => el.getBoundingClientRect().right)) - edge; })).toBeLessThanOrEqual(1);
});
