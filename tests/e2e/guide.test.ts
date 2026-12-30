import { createSharedLedger } from './support/api';
import { query, setAdminRole } from './support/db';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { forceTheme } from './support/theme';
import type { Page } from '@playwright/test';
import { test, expect } from './support/fixtures';
import { createE2ETransaction } from './support/testUser';

test('空帳本可試記、回看預算及明細，跳過後只在手動開啟時重看', async ({ authedPage: page }) => {
  await page.goto('/dashboard');
  const guide = page.getByRole('region', { name: '使用教學' });
  await expect(guide.getByText('第 1 步，共 3 步')).toBeVisible();
  await guide.getByRole('button', { name: '試記午餐' }).click();
  await expect(guide.getByText('已試記')).toBeVisible();
  await guide.getByRole('button', { name: '下一步' }).click();
  await expect(guide.getByText(/餐飲預算還剩 2,880/)).toBeVisible();
  await guide.getByRole('button', { name: '上一步' }).click();
  await expect(guide.getByText('記下今天的午餐')).toBeVisible();
  await guide.getByRole('button', { name: '下一步' }).click();
  await guide.getByRole('button', { name: '下一步' }).click();
  await expect(guide.getByText('找回這筆午餐費')).toBeVisible();
  await guide.getByRole('button', { name: '先看看' }).click();
  await page.reload();
  await expect(page.getByText('先記一筆今天花的錢')).toBeVisible();
  await expect(guide).toHaveCount(0);
  await page.getByRole('main').getByRole('button', { name: '使用教學' }).click();
  await expect(guide.getByText('記下今天的午餐')).toBeVisible();
  const tx = await page.request.get('/api/transactions');
  expect((await tx.json()).data).toEqual([]);
});

test('桌面首頁選課後可同時看見轉帳動畫、步驟和確認結果', async ({ authedPage: page }) => {
  await page.setViewportSize({ width: 1440, height: 960 });
  await page.goto('/dashboard');
  const guide = page.getByRole('main').getByRole('region', { name: '使用教學' });
  await guide.getByRole('button', { name: '更多教學' }).click();
  await guide.getByRole('searchbox').fill('轉帳');
  await guide.getByRole('button', { name: '帳戶與轉帳' }).click();
  await expect(guide.getByRole('heading', { name: '帳戶與轉帳' })).toBeFocused();
  await expect(guide.locator('[data-guide]')).toBeInViewport({ ratio: 0.99 });
  await expect(guide.getByText('確認結果')).toBeInViewport({ ratio: 1 });
});

test('手機網頁可以查找課程、保留及取消進度，減少動態時看到完整結果', async ({ authedPage: page }, info) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await forceTheme(page, 'dark');
  await page.emulateMedia({ reducedMotion: 'reduce' });
  const dialog = page.getByRole('dialog', { name: '使用教學' });
  const open = async () => {
    await page.goto('/more');
    await page.getByRole('button', { name: '使用教學' }).click();
    await dialog.getByRole('button', { name: '更多教學' }).click();
  };
  const search = dialog.getByRole('searchbox', { name: '搜尋教學' });
  const lesson = dialog.getByRole('button', { name: /把以前的紀錄搬進來/ });
  await open();
  await expect(dialog.getByText('0 / 50')).toBeVisible();
  await expect(dialog.getByText('管理使用者與註冊條件')).toHaveCount(0);
  await search.fill('找不到的關鍵字');
  await expect(dialog.getByRole('status')).toContainText('找不到相關教學');
  await search.fill('把以前的紀錄搬進來');
  await lesson.click();
  await expect(dialog.getByText('確認結果')).toBeVisible();
  // 減少動態時是三張靜態圖，沒有播放鍵。
  await expect(dialog.locator('[data-guide="still"] li')).toHaveCount(3);
  await expect(dialog.getByRole('button', { name: /重播動畫|暫停示範|播放示範/ })).toHaveCount(0);
  expect(await dialog.evaluate(el => el.getAnimations({ subtree: true }).filter(a => Number(a.effect?.getTiming().duration) > 1).length)).toBe(0);
  await dialog.getByRole('button', { name: '標為已學' }).click();
  await expect(dialog.getByRole('status')).toContainText('已學完');
  await assertNoSeriousA11yViolations(page, info, 'guide-dark');
  await page.reload();
  await open();
  await expect(dialog.getByText('1 / 50')).toBeVisible();
  await search.fill('把以前的紀錄搬進來');
  await lesson.click();
  await dialog.getByRole('button', { name: '取消已學' }).click();
  await dialog.getByRole('button', { name: '教學目錄', exact: true }).click();
  await expect(dialog.getByText('0 / 50')).toBeVisible();
  await expect(search).toHaveValue('把以前的紀錄搬進來');
  await lesson.click();
  await dialog.getByRole('link', { name: '前往功能' }).click();
  await expect(page).toHaveURL(/\/settings\/export$/);
  await expect(dialog).toBeHidden();
});

test('桌面管理員可從帳號選單查看管理課，重開教學可直接記帳', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  await page.goto('/finance/transactions');
  await page.getByRole('button', { name: '外觀與帳號', exact: true }).click();
  await page.locator('.shell-menu').getByRole('button', { name: '使用教學' }).click();
  const dialog = page.getByRole('dialog', { name: '使用教學' });
  await dialog.getByRole('button', { name: '更多教學' }).click();
  await expect(dialog.getByText('0 / 60')).toBeVisible();
  await dialog.getByRole('button', { name: '管理使用者與註冊條件' }).click();
  await expect(dialog.getByRole('link', { name: '前往功能' })).toHaveAttribute('href', '/settings/admin');
  await dialog.getByRole('button', { name: /下一課/ }).click();
  await dialog.getByRole('button', { name: /上一課/ }).click();
  await expect(dialog.getByRole('heading', { name: '管理使用者與註冊條件' })).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(dialog).toBeHidden();
  await page.getByRole('main').getByRole('button', { name: '使用教學' }).click();
  await dialog.getByRole('button', { name: '記一筆', exact: true }).click();
  await expect(page.locator('#transaction-amount')).toBeVisible();
  await expect(dialog).toBeHidden();
});

test('只能看的人打開教學，直接是目錄，不教他記帳', async ({ authedPage: page, testUser }) => {
  const ledger = await createSharedLedger(page, '教學唯讀帳本');
  try {
    await query("UPDATE ledger_members SET role = 'viewer' WHERE ledger_id = $1 AND user_id = $2", [ledger.id, testUser.id]);
    await page.addInitScript(id => window.localStorage.setItem('assetpilot.active-ledger-id', id), ledger.id);
    await page.goto('/dashboard');
    await page.getByRole('main').getByRole('button', { name: '使用教學' }).click();
    const guide = page.getByRole('dialog', { name: '使用教學' });
    await expect(guide.getByRole('heading', { name: '教學目錄' })).toBeFocused();
    await expect(guide.getByText('要記自己的，從左上角換回個人帳本。')).toBeVisible();
    // 前面沒有入門三步，不能說「回到入門教學」。
    for (const name of ['試記午餐', '記一筆', '回到入門教學']) await expect(guide.getByRole('button', { name, exact: true })).toHaveCount(0);
    await guide.getByRole('button', { name: '看懂首頁' }).click();
    await expect(guide.getByRole('heading', { name: '看懂首頁' })).toBeFocused();
    await guide.getByRole('button', { name: '教學目錄' }).click();
    await expect(guide.getByRole('searchbox', { name: '搜尋教學' })).toBeVisible();
    await page.goBack();
    await expect(guide).toBeHidden();
  } finally {
    await query('DELETE FROM financial_ledgers WHERE id = $1', [ledger.id]);
  }
});

for (const reducedMotion of ['no-preference', 'reduce'] as const) {
  test('桌面與手機的試記動畫及鍵盤操作 ' + reducedMotion, async ({ authedPage: page }, info) => {
    await forceTheme(page, 'light');
    await page.emulateMedia({ reducedMotion });
    await page.goto('/dashboard');
    const guide = page.getByRole('main').getByRole('region', { name: '使用教學' });
    await expect(guide.getByText('記下今天的午餐')).toBeVisible();
    const shots = process.env.AP_GUIDE_SHOTS;
    const capture = async (name: string) => {
      if (shots) await guide.screenshot({ path: shots + '/' + reducedMotion + '-' + name + '.png' });
    };
    await page.setViewportSize({ width: 1440, height: 960 });
    await page.evaluate(() => document.fonts.ready);
    if (shots) await guide.evaluate(el => Promise.all(el.getAnimations({ subtree: true }).map(a => a.finished.catch(() => {}))));
    await capture('first');
    await guide.getByRole('button', { name: '試記午餐' }).press('Enter');
    await expect(guide.getByRole('button', { name: '重播動畫' })).toBeFocused();
    if (shots) {
      await capture('early');
      await capture('middle');
      await page.waitForTimeout(800);
      await capture('settled');
    }
    await guide.getByRole('button', { name: '下一步' }).press('Enter');
    await expect(guide.getByText('這個月還能花多少？')).toBeVisible();
    await guide.evaluate(el => Promise.all(el.getAnimations({ subtree: true }).map(a => a.finished.catch(() => {}))));
    await capture('budget');
    if (reducedMotion === 'no-preference') await assertNoSeriousA11yViolations(page, info, 'guide-light');
    for (const width of [2560, 1920, 390, 320]) {
      await page.setViewportSize({ width, height: 900 });
      expect(await guide.evaluate(el => el.scrollWidth <= el.clientWidth + 1)).toBe(true);
      if (width === 390) await capture('phone');
    }
    await guide.getByRole('button', { name: '更多教學' }).click();
    await guide.getByRole('searchbox').fill('轉帳');
    await guide.getByRole('button', { name: '帳戶與轉帳' }).click();
    await expect(guide.getByText('確認結果')).toBeVisible();
    if (reducedMotion === 'no-preference') await expect(guide.locator('[data-guide="ended"]')).toBeVisible({ timeout: 20_000 });
    await capture('topic');
    await page.evaluate(() => { document.documentElement.style.fontSize = '200%'; });
    expect(await guide.evaluate(el => el.scrollWidth <= el.clientWidth + 1)).toBe(true);
  });
}

/** 頁面閒下來時會先把教學載好。拿掉這件事，才測得到「還沒載好就按」。 */
const neverIdle = (page: Page) => page.addInitScript(() => { window.requestIdleCallback = () => 0; });
const CODE = '**/_next/static/chunks/**';

test('教學載不到：跳提示、頁面和選取都留著，連上後按一次就打開', async ({ authedPage: page, testUser }) => {
  await neverIdle(page);
  await createE2ETransaction(testUser.id, { amount: 120, date: await page.evaluate(() => new Date().toLocaleDateString('sv', { timeZone: 'Asia/Taipei' })), note: '午餐' });
  await page.goto('/finance/transactions');
  const pick = page.getByRole('checkbox', { name: '選取「午餐」' });
  await pick.check();
  await page.waitForLoadState('networkidle');
  await page.route(CODE, (route) => route.abort());
  const open = async () => {
    await page.getByRole('button', { name: '外觀與帳號', exact: true }).click();
    await page.locator('.shell-menu').getByRole('button', { name: '使用教學' }).click();
  };
  const dialog = page.getByRole('dialog', { name: '使用教學' });
  await open();
  await expect(page.getByText('教學打不開')).toBeVisible();
  await expect(dialog).toHaveCount(0);
  await expect(pick).toBeChecked();

  await page.unroute(CODE);
  await open();
  await expect(dialog.getByText('記下今天的午餐')).toBeVisible();
});

test('教學還在下載：視窗馬上打開、可以先關掉，載好就換成內容', async ({ authedPage: page }) => {
  await neverIdle(page);
  await page.goto('/more');
  await page.waitForLoadState('networkidle');
  let release = () => {};
  const waiting = new Promise<void>((resolve) => { release = resolve; });
  await page.route(CODE, async (route) => { await waiting; await route.continue(); });
  const dialog = page.getByRole('dialog', { name: '使用教學' }), button = page.getByRole('button', { name: '使用教學' });
  await button.click();
  await expect(dialog.locator('[aria-busy="true"]')).toBeVisible();
  await dialog.getByRole('button', { name: '跳過' }).click();
  await expect(dialog).toHaveCount(0);
  await expect(button).toBeFocused();
  await button.click();
  release();
  await expect(dialog.getByText('記下今天的午餐')).toBeVisible();
  // 內容換上來以後，焦點還在視窗裡，Esc 關得掉。
  await page.keyboard.press('Escape');
  await expect(dialog).toHaveCount(0);
});

test('頁面閒下來就先載好，之後斷線也打得開', async ({ authedPage: page }) => {
  await page.goto('/more');
  await expect.poll(() => page.evaluate(() => performance.getEntriesByType('resource').length)).toBeGreaterThan(5);
  await page.waitForLoadState('networkidle');
  await page.waitForTimeout(1000);
  await page.context().setOffline(true);
  await page.getByRole('button', { name: '使用教學' }).click();
  await expect(page.getByRole('dialog', { name: '使用教學' }).getByText('記下今天的午餐')).toBeVisible();
});

test('新的人第一次打開首頁，教學載不到時照樣有開始記帳的按鈕', async ({ authedPage: page }) => {
  // 只擋教學那一支：裡面才有「試記午餐」這種只在教學出現的程式。
  await page.route(CODE, async (route) => {
    const response = await route.fetch();
    if ((await response.text()).includes('assetpilot:guide-progress')) await route.abort();
    else await route.fulfill({ response });
  });
  await page.goto('/dashboard');
  const main = page.getByRole('main');
  await expect(main.getByText('先記一筆今天花的錢')).toBeVisible();
  await expect(main.getByRole('button', { name: '記一筆' })).toBeVisible();
});

test('字放大後圖在畫面外：按某一步會先捲回圖，看得到才開始播', async ({ authedPage: page }) => {
  await page.setViewportSize({ width: 390, height: 700 });
  await page.goto('/more');
  await page.getByRole('button', { name: '使用教學' }).click();
  const dialog = page.getByRole('dialog', { name: '使用教學' });
  await dialog.getByRole('button', { name: '更多教學' }).click();
  await dialog.getByRole('searchbox').fill('轉帳');
  await dialog.getByRole('button', { name: '帳戶與轉帳' }).click();
  await page.evaluate(() => { document.documentElement.style.fontSize = '200%'; });
  const player = dialog.locator('[data-guide]'), art = player.locator('svg').last();
  await player.getByRole('button', { name: '暫停示範' }).click();
  const third = player.getByRole('listitem').nth(2).getByRole('button');
  await third.evaluate((el) => el.scrollIntoView({ block: 'center' }));
  await expect(art).not.toBeInViewport();
  await third.click();
  await expect(art).toBeInViewport({ ratio: 0.9 });
  await expect(player).toHaveAttribute('data-guide', 'playing');
  await expect(third).toHaveAttribute('aria-current', 'step');
});
