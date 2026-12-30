// tests/e2e/invite-link.test.ts — 邀請信的連結要到得了：從網頁信箱點、用 Apple 登入、換帳號
import { createHash, randomBytes, randomUUID } from 'node:crypto';
import type { Page } from '@playwright/test';
import { query } from './support/db';
import { test as base, expect } from './support/fixtures';
import { clickFromWebmail, returnFromApple, strictLogin } from './support/foreign';
import { createE2ETestUser, deleteE2ETestUser } from './support/testUser';

/** 小華邀請登入的人一起記帳。link 是信裡的連結。 */
const test = base.extend<{ invited: { ledgerId: string; link: string } }>({
  invited: async ({ testUser }, use) => {
    const owner = await createE2ETestUser({ displayName: '小華' });
    const ledgerId = randomUUID(), token = randomBytes(32).toString('hex'), now = Date.now();
    await query('INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at) VALUES ($1, $2, $3, $4, 1, $5, $5)', [ledgerId, '我們家', owner.id, `ledger-${ledgerId}`, now]);
    await query('INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES ($1, $2, $3, $4)', [ledgerId, owner.id, 'owner', now]);
    await query('INSERT INTO ledger_invitations (id, ledger_id, email, role, token_hash, invited_by, created_at, expires_at) VALUES ($1, $2, $3, $4, $5, $6, $7, $8)', [randomUUID(), ledgerId, testUser.email, 'editor', createHash('sha256').update(token).digest('hex'), owner.id, now, now + 864e5]);
    await use({ ledgerId, link: `/settings/ledgers?invite=${token}` });
    await query('DELETE FROM financial_ledgers WHERE id = $1', [ledgerId]);
    await deleteE2ETestUser(owner.id);
  },
});

const card = (page: Page) => page.locator('[data-invite]');
const passkey = (page: Page) => page.getByRole('button', { name: '使用 Passkey 登入' });

test('已經登入的人從網頁信箱點進來，直接看到邀請', async ({ page, baseURL, invited, testUser }) => {
  await strictLogin(page, baseURL!, testUser.token);
  await clickFromWebmail(page, baseURL + invited.link);
  await expect(page).toHaveURL(invited.link);
  await expect(card(page)).toHaveAttribute('data-invite', 'open');
});

test('用 Apple 登入回來，直接看到邀請', async ({ page, baseURL, invited, testUser }) => {
  await returnFromApple(page, baseURL!, testUser.token, invited.link);
  await expect(page).toHaveURL(invited.link);
  await expect(card(page)).toHaveAttribute('data-invite', 'open');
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
    await card(page).getByRole('button', { name: '加入帳本' }).click();
    await expect(card(page)).toContainText(`你現在用 ${wrong.email} 登入`);

    await googleSignsIn(page, testUser.token);
    await card(page).getByRole('button', { name: '去登出' }).click();
    await expect(page).toHaveURL((url) => url.pathname === '/login' && url.searchParams.get('returnTo') === invited.link);
    await page.getByRole('button', { name: '使用 Google 登入' }).click();
    await expect(page).toHaveURL(invited.link);
    await card(page).getByRole('button', { name: '加入帳本' }).click();
    await expect(page.getByRole('combobox', { name: '目前帳本', exact: true })).toHaveValue(invited.ledgerId);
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
