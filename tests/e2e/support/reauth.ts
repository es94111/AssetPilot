// tests/e2e/support/reauth.ts — 重新驗證身分的瀏覽器測試共用的準備步驟
import type { CDPSession, Page } from '@playwright/test';
import { expect } from './fixtures';
import { ageE2ELogins, createE2ELogin } from './testUser';

export const ACCOUNT_SECURITY = '/settings/account?open=security';

/** Chromium 的虛擬驗證器，伺服器會真的檢查簽章。 */
export async function addAuthenticator(page: Page): Promise<{ cdp: CDPSession; authenticatorId: string }> {
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('WebAuthn.enable');
  const { authenticatorId } = await cdp.send('WebAuthn.addVirtualAuthenticator', {
    options: { protocol: 'ctap2', transport: 'internal', hasResidentKey: true, hasUserVerification: true, isUserVerified: true, automaticPresenceSimulation: true },
  });
  return { cdp, authenticatorId };
}

export async function openSecuritySettings(page: Page) {
  await page.goto('/settings/account');
  await expect(page.getByRole('heading', { name: '登入方式', exact: true })).toBeVisible();
}

/** 只有 Google 的人。按下重新登入時，Google 的部分由測試代替，回來就是新的登入。 */
export async function googleOnly(page: Page, userId: string) {
  await ageE2ELogins(userId);
  await page.route('**/api/config', route => route.fulfill({ json: { googleClientId: 'e2e-client', googleCodeFlow: true, turnstileSiteKey: null } }));
  await page.route('https://accounts.google.com/**', route => route.fulfill({
    contentType: 'text/javascript',
    body: `window.google = { accounts: { oauth2: { initCodeClient: (options) => ({ requestCode: () => options.callback({ code: 'e2e-code' }) }) } } };`,
  }));
  // 測試伺服器沒有設定 Google，不會把它當成有效的登入方式，所以只替換這兩個欄位。伺服器的判斷由 Go 測試覆蓋。
  await page.route('**/api/account/passkey/challenge', async route => {
    const response = await route.fetch();
    await route.fulfill({ response, json: { ...(await response.json()), reauth: 'login' } });
  });
  await page.route(/\/api\/account\/(settings\/delete|recovery-codes)$/, async route => {
    const response = await route.fetch();
    const body = await response.json();
    await route.fulfill({ response, json: body.reauthRequired === false ? { ...body, reauthRequired: true } : body });
  });
  await page.route('**/api/auth/google', async route => route.fulfill({
    json: { user: {}, currentLogin: null },
    headers: { 'set-cookie': `authToken=${await createE2ELogin(userId)}; Path=/; HttpOnly` },
  }));
}

/** 按下重新登入，登入完成後回到 returnTo。 */
export async function signInAgain(page: Page, baseURL?: string, returnTo = ACCOUNT_SECURITY) {
  await page.getByRole('button', { name: '重新登入' }).click();
  await expect(page).toHaveURL(url => url.pathname === '/login' && url.searchParams.get('returnTo') === returnTo);
  await page.unroute('**/api/account/passkey/challenge');
  await page.getByRole('button', { name: /Google/ }).click();
  await expect(page).toHaveURL(`${baseURL}${returnTo}`);
}
