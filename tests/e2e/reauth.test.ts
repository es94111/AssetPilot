// tests/e2e/reauth.test.ts — 新增登入方式前重新驗證身分
//
// 登入超過五分鐘的三種人各走一次：有 Passkey、只有 Google、完全沒有登入方式。
// Passkey 用 Chromium 的虛擬驗證器，伺服器會真的檢查簽章。
import type { CDPSession, Page } from '@playwright/test';
import { getDB, queryOne } from '../../lib/db';
import { createLoginSession } from '../../lib/sessionHelpers';
import { test, expect } from './support/fixtures';

const passkeys = (userId: string) => Number(queryOne('SELECT COUNT(*) AS n FROM passkey_credentials WHERE user_id = ?', [userId])?.n);
const signedInLongAgo = (userId: string) => getDB().run('UPDATE login_sessions SET login_at = login_at - 600000 WHERE user_id = ?', [userId]);

async function addAuthenticator(page: Page): Promise<{ cdp: CDPSession; authenticatorId: string }> {
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('WebAuthn.enable');
  const { authenticatorId } = await cdp.send('WebAuthn.addVirtualAuthenticator', {
    options: { protocol: 'ctap2', transport: 'internal', hasResidentKey: true, hasUserVerification: true, isUserVerified: true, automaticPresenceSimulation: true },
  });
  return { cdp, authenticatorId };
}

async function openSecuritySettings(page: Page) {
  await page.goto('/settings/account');
  await page.getByText('帳號與安全', { exact: true }).click();
}

const add = (page: Page) => page.getByRole('button', { name: '+ 新增 Passkey' });

test.afterEach(({ testUser }) => {
  getDB().run('DELETE FROM passkey_credentials WHERE user_id = ?', [testUser.id]);
});

test('someone without any sign-in method adds a passkey in one step', async ({ authedPage: page, testUser }) => {
  await addAuthenticator(page);
  signedInLongAgo(testUser.id);
  await openSecuritySettings(page);
  await add(page).click();
  await expect.poll(() => passkeys(testUser.id)).toBe(1);
  await expect(page.getByText('尚未註冊任何 Passkey')).toHaveCount(0);
  await expect(page.getByRole('button', { name: '用 Passkey 確認' })).toHaveCount(0);
});

test('someone with a passkey confirms it before creating another', async ({ authedPage: page, testUser }) => {
  const { cdp, authenticatorId } = await addAuthenticator(page);
  await openSecuritySettings(page);
  await add(page).click();
  await expect.poll(() => passkeys(testUser.id)).toBe(1);

  signedInLongAgo(testUser.id);
  const prompts: string[] = [];
  await cdp.send('WebAuthn.enable');
  cdp.on('WebAuthn.credentialAsserted', () => prompts.push('confirm'));
  cdp.on('WebAuthn.credentialAdded', () => prompts.push('create'));

  // 沒有通過時說明原因，還沒有開始建立新的 Passkey。
  await cdp.send('WebAuthn.setUserVerified', { authenticatorId, isUserVerified: false });
  await add(page).click();
  await expect(page.getByText('請先用現有的 Passkey 確認是你本人', { exact: false })).toBeVisible();
  await expect(page.getByRole('alert').filter({ hasText: '沒有完成確認' })).toBeVisible();
  await expect(page.getByRole('button', { name: '重新登入' })).toBeEnabled();
  expect(prompts).toEqual([]);

  await cdp.send('WebAuthn.setUserVerified', { authenticatorId, isUserVerified: true });
  await page.getByRole('button', { name: '用 Passkey 確認' }).click();
  await expect(page.getByText('已確認是你本人', { exact: false })).toBeVisible();
  expect(prompts).toEqual(['confirm']);
  expect(passkeys(testUser.id)).toBe(1);

  // 第二次系統提示由另一次按下按鈕觸發，Safari 才不會擋下。
  await page.getByRole('button', { name: '建立新的 Passkey' }).click();
  await expect.poll(() => passkeys(testUser.id)).toBe(2);
  expect(prompts).toEqual(['confirm', 'create']);
  await expect(add(page)).toBeEnabled();
});

test('linking Google also asks for the passkey before opening the Google window', async ({ authedPage: page, testUser }) => {
  await addAuthenticator(page);
  await page.route('**/api/config', route => route.fulfill({ json: { googleClientId: 'e2e-client', googleCodeFlow: true, turnstileSiteKey: null } }));
  await page.route('https://accounts.google.com/**', route => route.fulfill({
    contentType: 'text/javascript',
    body: `window.google = { accounts: { oauth2: { initCodeClient: (options) => ({ requestCode: () => { window.opened = true; options.error_callback({ type: 'popup_closed' }); } }) } } };`,
  }));
  await openSecuritySettings(page);
  await add(page).click();
  await expect.poll(() => passkeys(testUser.id)).toBe(1);
  signedInLongAgo(testUser.id);

  const link = page.getByRole('button', { name: '綁定 Google 帳號' });
  await link.click();
  await page.getByRole('button', { name: '用 Passkey 確認' }).click();
  await expect(page.getByText('已確認是你本人', { exact: false })).toBeVisible();
  expect(await page.evaluate(() => (window as any).opened)).toBeUndefined();
  await link.click();
  await expect.poll(() => page.evaluate(() => (window as any).opened)).toBe(true);
});

test('someone with only Google signs in again and comes back to finish', async ({ authedPage: page, testUser, baseURL }) => {
  await addAuthenticator(page);
  signedInLongAgo(testUser.id);
  await page.route('**/api/config', route => route.fulfill({ json: { googleClientId: 'e2e-client', googleCodeFlow: true, turnstileSiteKey: null } }));
  await page.route('https://accounts.google.com/**', route => route.fulfill({
    contentType: 'text/javascript',
    body: `window.google = { accounts: { oauth2: { initCodeClient: (options) => ({ requestCode: () => options.callback({ code: 'e2e-code' }) }) } } };`,
  }));
  // 測試伺服器沒有設定 Google，不會把它當成有效的登入方式，所以只替換這個欄位。伺服器的判斷由 Go 測試覆蓋。
  await page.route('**/api/account/passkey/challenge', async route => {
    const response = await route.fetch();
    await route.fulfill({ response, json: { ...(await response.json()), reauth: 'login' } });
  });
  await page.route('**/api/auth/google', route => route.fulfill({
    json: { user: {}, currentLogin: null },
    headers: { 'set-cookie': `authToken=${createLoginSession(testUser.id, 0, {}).token}; Path=/; HttpOnly` },
  }));

  await openSecuritySettings(page);
  await add(page).click();
  await expect(page.getByText('請重新登入，五分鐘內再新增', { exact: false })).toBeVisible();
  await page.getByRole('button', { name: '重新登入' }).click();
  await expect(page).toHaveURL(url => url.pathname === '/login' && url.searchParams.get('returnTo') === '/settings/account?open=security');
  await page.unroute('**/api/account/passkey/challenge');
  await page.getByRole('button', { name: /Google/ }).click();

  // 回來時已經展開剛才的區塊，直接再按一次就完成。
  await expect(page).toHaveURL(`${baseURL}/settings/account?open=security`);
  await add(page).click();
  await expect.poll(() => passkeys(testUser.id)).toBe(1);
});
