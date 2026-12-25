// 每一頁都能打開，而且瀏覽器接手時的內容和伺服器送出的一致。
//
// 靜態網頁在建置時就產生好。只要有一處用到當下的時間、時區或使用者資料，
// React 就會丟掉整頁重畫並回報錯誤，畫面看起來正常卻會閃一下。
import { readdirSync } from 'node:fs';
import path from 'node:path';
import { test, expect } from './support/fixtures';

const SKIP = /^\/(app\/line-callback|auth\/line\/callback|oauth\/authorize)$/; // 已停用的頁面；授權頁另外測試
const pages = readdirSync('app', { recursive: true, encoding: 'utf8' })
  .filter((file) => path.basename(file) === 'page.tsx' && !file.startsWith('api'))
  // (shell) 這種資料夾只用來分組，不在網址裡。
  .map((file) => `/${path.dirname(file).split(path.sep).filter((part) => part !== '.' && !part.startsWith('(')).join('/')}`)
  .filter((page) => !SKIP.test(page))
  .sort();

test('every page opens without rendering errors', async ({ authedPage }) => {
  test.setTimeout(180_000);
  const errors: string[] = [];
  let current = '';
  authedPage.on('pageerror', (error) => errors.push(`${current}: ${error.message.slice(0, 200)}`));
  for (const page of pages) {
    current = page;
    // App 的回呼頁一載入就改開手機 App，等不到載入完成。
    const response = await authedPage.goto(page, { waitUntil: page.startsWith('/app/') ? 'commit' : 'load' });
    expect(response?.status(), page).toBe(200);
    await expect(authedPage.locator('main, h1').first(), page).toBeVisible();
    await authedPage.waitForTimeout(150); // 等 React 接手
  }
  expect(errors).toEqual([]);
});

test('switching pages inside the app does not reload the document', async ({ authedPage }) => {
  await authedPage.goto('/dashboard');
  await expect(authedPage.locator('main')).toBeVisible();
  await authedPage.evaluate(() => { (window as unknown as { stay: boolean }).stay = true; });
  for (const target of ['/finance/transactions', '/stocks/portfolio', '/finance/reports']) {
    await authedPage.locator(`a[href="${target}"]:visible`).first().click();
    await expect(authedPage).toHaveURL(new RegExp(`${target}(\\?|$)`));
    await expect(authedPage.locator('main')).toBeVisible();
  }
  expect(await authedPage.evaluate(() => (window as unknown as { stay?: boolean }).stay)).toBe(true);
});

test('the offline cache is renamed on every release, so old files are cleaned up', async ({ request }) => {
  expect(await (await request.get('/sw.js')).text()).toMatch(/const VERSION = '\d+\.\d+\.\d+-[a-f0-9]{8}';/);
});

test('switching pages after the session ends goes to the login page', async ({ authedPage, context }) => {
  await authedPage.goto('/finance/goals');
  await expect(authedPage.locator('main')).toBeVisible();
  await authedPage.waitForLoadState('networkidle'); // 還在讀取的 API 收到 401 也會轉去登入頁，這裡只測切換頁面
  await context.clearCookies();
  await authedPage.locator('a[href="/finance/transactions"]:visible').first().click();
  await expect(authedPage).toHaveURL(/\/login$/);
});
