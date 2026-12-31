// tests/e2e/invite-link.test.ts — 邀請信的連結要到得了：從網頁信箱點、用 Apple 登入、換帳號
import type { Page } from '@playwright/test';
import { test as base, expect } from './support/fixtures';
import { clickFromWebmail, returnFromApple, strictLogin } from './support/foreign';
import { invite, openLedger, removeLedger } from './support/invites';
import { createE2ETestUser, deleteE2ETestUser } from './support/testUser';

/** 小華邀請登入的人一起記帳。link 是信裡的連結。 */
const test = base.extend<{ invited: { ledgerId: string; link: string } }>({
  invited: async ({ testUser }, use) => {
    const owner = await createE2ETestUser({ displayName: '小華' });
    const ledger = await openLedger(owner, '我們家');
    const { token } = await invite({ ledger, from: owner, to: testUser.email });
    await use({ ledgerId: ledger.id, link: `/settings/ledgers?invite=${token}` });
    await removeLedger(ledger.id);
    await deleteE2ETestUser(owner.id);
  },
});

const card = (page: Page) => page.locator('[data-invite]');
const passkey = (page: Page) => page.getByRole('button', { name: '使用 Passkey 登入' });

test('已經登入的人從網頁信箱點進來，直接看到邀請', async ({ page, baseURL, invited, testUser }) => {
  await strictLogin(page, baseURL!, testUser.token);
  await clickFromWebmail(page, baseURL + invited.link);
  await expect(page).toHaveURL(invited.link);
  await expect(card(page)).toHaveAttribute('data-invite', 'offer');
});

test('權杖不會跟著 Referer 送出去，連最先要的那幾十個檔案也一樣', async ({ page, baseURL, invited, testUser }) => {
  const token = new URL(invited.link, baseURL).searchParams.get('invite')!, seen: Promise<string | undefined>[] = [];
  page.on('request', (request) => seen.push(request.allHeaders().then((all) => all.referer, () => undefined)));
  await page.goto(invited.link); // 沒有登入，停在登入頁
  await expect(page.getByText('登入後就能打開共用帳本的邀請')).toBeVisible();
  await strictLogin(page, baseURL!, testUser.token);
  await page.goto(invited.link);
  await expect(card(page)).toHaveAttribute('data-invite', 'offer');
  await page.waitForLoadState('networkidle');
  const referers = (await Promise.all(seen)).filter((referer) => referer !== undefined);
  expect(referers.length).toBeGreaterThan(20);
  expect(referers.filter((referer) => referer.includes(token))).toEqual([]);
});

test('用 Apple 登入回來，直接看到邀請', async ({ page, baseURL, invited, testUser }) => {
  await returnFromApple(page, baseURL!, testUser.token, invited.link);
  await expect(page).toHaveURL(invited.link);
  await expect(card(page)).toHaveAttribute('data-invite', 'offer');
});

test('擁有者自己傳的網址沒有權杖，登入以後一樣回到帳本與成員', async ({ page, baseURL, testUser }) => {
  const shared = '/settings/ledgers?invited=1&openExternalBrowser=1';
  await page.goto(shared);
  await expect(page.getByText('登入後就能打開共用帳本的邀請')).toBeVisible();

  // 登入過期的人由伺服器另外處理，只留下 invited=1。
  await strictLogin(page, baseURL!, 'expired');
  await googleSignsIn(page, testUser.token);
  await page.goto(shared);
  await expect(page.getByText('登入後就能打開共用帳本的邀請')).toBeVisible();
  await page.getByRole('button', { name: '使用 Google 登入' }).click();
  await expect(page).toHaveURL('/settings/ledgers?invited=1');
  await expect(page.locator('[data-ledger]')).toHaveCount(1);

  await clickFromWebmail(page, baseURL + shared);
  await expect(page).toHaveURL(shared);
  await expect(page.locator('[data-ledger]')).toHaveCount(1);
});

test('沒有登入的停在登入頁，重新確認身分的也不會自己跳走', async ({ page, baseURL, invited, testUser }) => {
  await clickFromWebmail(page, baseURL + invited.link);
  await expect(page.getByText('登入後就能打開共用帳本的邀請')).toBeVisible();
  await expect(passkey(page)).toBeEnabled();

  await strictLogin(page, baseURL!, testUser.token);
  await page.goto(`/login?returnTo=${encodeURIComponent('/settings/account?open=security')}&renew=1`);
  await expect(passkey(page)).toBeEnabled();
  await page.waitForLoadState('networkidle');
  expect(new URL(page.url()).pathname).toBe('/login');
});

test('登入失效時不會在登入頁和邀請之間來回跳', async ({ page, baseURL, invited, testUser }) => {
  // 身分還查得到，但那一頁的資料說要重新登入。
  await strictLogin(page, baseURL!, testUser.token);
  await page.route('**/api/ledgers', (route) => route.fulfill({ status: 401, json: { error: '請先登入' } }));
  await clickFromWebmail(page, baseURL + invited.link);
  await expect(page.getByText('登入後就能打開共用帳本的邀請')).toBeVisible();
  await page.waitForLoadState('networkidle');
  expect(new URL(page.url()).searchParams.get('returnTo')).toBe(invited.link);
});

test('登入的不是收到信的帳號：登出換一個，回到同一份邀請', async ({ page, baseURL, invited, testUser }) => {
  const wrong = await createE2ETestUser({ displayName: '別的信箱' });
  try {
    await strictLogin(page, baseURL!, wrong.token);
    await page.goto(invited.link);
    await expect(card(page)).toHaveAttribute('data-invite', 'wrong');
    await expect(card(page)).toContainText(`你現在用 ${wrong.email} 登入`);

    await googleSignsIn(page, testUser.token);
    await card(page).getByRole('button', { name: '換帳號登入' }).click();
    await expect(page).toHaveURL((url) => url.pathname === '/login' && url.searchParams.get('returnTo') === invited.link);
    await page.getByRole('button', { name: '使用 Google 登入' }).click();
    await expect(page).toHaveURL(invited.link);
    await card(page).getByRole('button', { name: '加入帳本' }).click();
    await expect(page.getByRole('combobox', { name: '目前帳本', exact: true })).toHaveValue(invited.ledgerId);
    await expect(page).toHaveURL('/dashboard');
  } finally {
    await deleteE2ETestUser(wrong.id);
  }
});

/** Google 視窗與伺服器的回答由測試代替，登入成功後就是 token 那個人。 */
async function googleSignsIn(page: Page, token: string) {
  await page.route('**/api/config', (route) => route.fulfill({ json: { googleClientId: 'e2e-client', googleCodeFlow: true, turnstileSiteKey: null } }));
  await page.route('https://accounts.google.com/**', (route) => route.fulfill({
    contentType: 'text/javascript',
    body: `window.google = { accounts: { oauth2: { initCodeClient: (options) => ({ requestCode: () => options.callback({ code: 'e2e-code' }) }) } } };`,
  }));
  await page.route('**/api/auth/google', (route) => route.fulfill({
    json: { user: {}, currentLogin: null }, headers: { 'set-cookie': `authToken=${token}; Path=/; HttpOnly; Secure; SameSite=Strict` },
  }));
}
