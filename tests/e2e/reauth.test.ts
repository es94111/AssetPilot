// tests/e2e/reauth.test.ts — 新增登入方式前重新驗證身分
//
// 登入超過五分鐘的三種人各走一次：有 Passkey、只有 Google、完全沒有登入方式。
// Passkey 用 Chromium 的虛擬驗證器，伺服器會真的檢查簽章。
import type { CDPSession, Page } from '@playwright/test';
import { test, expect } from './support/fixtures';
import { ageE2ELogins, countE2EPasskeys, createE2ELogin } from './support/testUser';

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

test('someone without any sign-in method adds a passkey in one step', async ({ authedPage: page, testUser }) => {
  await addAuthenticator(page);
  await ageE2ELogins(testUser.id);
  await openSecuritySettings(page);
  await add(page).click();
  await expect.poll(() => countE2EPasskeys(testUser.id)).toBe(1);
  await expect(page.getByText('尚未註冊任何 Passkey')).toHaveCount(0);
  await expect(page.getByRole('button', { name: '用 Passkey 確認' })).toHaveCount(0);
});

test('someone with a passkey confirms it before creating another', async ({ authedPage: page, testUser }) => {
  const { cdp, authenticatorId } = await addAuthenticator(page);
  await openSecuritySettings(page);
  await add(page).click();
  await expect.poll(() => countE2EPasskeys(testUser.id)).toBe(1);

  await ageE2ELogins(testUser.id);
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
  expect(await countE2EPasskeys(testUser.id)).toBe(1);

  // 第二次系統提示由另一次按下按鈕觸發，Safari 才不會擋下。
  await page.getByRole('button', { name: '建立新的 Passkey' }).click();
  await expect.poll(() => countE2EPasskeys(testUser.id)).toBe(2);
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
  await expect.poll(() => countE2EPasskeys(testUser.id)).toBe(1);
  await ageE2ELogins(testUser.id);

  const link = page.getByRole('button', { name: '綁定 Google 帳號' });
  await link.click();
  await page.getByRole('button', { name: '用 Passkey 確認' }).click();
  await expect(page.getByText('已確認是你本人', { exact: false })).toBeVisible();
  expect(await page.evaluate(() => (window as any).opened)).toBeUndefined();
  await link.click();
  await expect.poll(() => page.evaluate(() => (window as any).opened)).toBe(true);
});

/** 只有 Google 的人。按下重新登入時，Google 的部分由測試代替，回來就是新的登入。 */
async function googleOnly(page: Page, userId: string) {
  await ageE2ELogins(userId);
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
  await page.route('**/api/auth/google', async route => route.fulfill({
    json: { user: {}, currentLogin: null },
    headers: { 'set-cookie': `authToken=${await createE2ELogin(userId)}; Path=/; HttpOnly` },
  }));
}

async function signInAgain(page: Page, baseURL?: string) {
  await expect(page.getByText('請重新登入，五分鐘內再操作一次', { exact: false })).toBeVisible();
  await page.getByRole('button', { name: '重新登入' }).click();
  await expect(page).toHaveURL(url => url.pathname === '/login' && url.searchParams.get('returnTo') === '/settings/account?open=security');
  await page.unroute('**/api/account/passkey/challenge');
  await page.getByRole('button', { name: /Google/ }).click();
  await expect(page).toHaveURL(`${baseURL}/settings/account?open=security`);
}

test('someone with only Google signs in again and comes back to finish', async ({ authedPage: page, testUser, baseURL }) => {
  await addAuthenticator(page);
  await googleOnly(page, testUser.id);
  await openSecuritySettings(page);
  await add(page).click();
  await signInAgain(page, baseURL);

  // 回來時已經展開剛才的區塊，直接再按一次就完成。
  await add(page).click();
  await expect.poll(() => countE2EPasskeys(testUser.id)).toBe(1);
});

test('recovery codes and account deletion offer to sign in again when there is no passkey', async ({ authedPage: page, testUser, baseURL }) => {
  await googleOnly(page, testUser.id);
  await openSecuritySettings(page);
  await page.getByRole('button', { name: '刪除我的帳號' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByRole('textbox').fill(testUser.email);
  await dialog.getByRole('button', { name: '永久刪除帳號' }).click();
  await expect(dialog.getByText('請重新登入，五分鐘內再操作一次', { exact: false })).toBeVisible();
  await expect(dialog.getByRole('button', { name: '重新登入' })).toBeEnabled();
  await dialog.getByRole('button', { name: '取消' }).click();

  await page.getByRole('button', { name: '產生復原碼' }).click();
  await signInAgain(page, baseURL);
  await page.getByRole('button', { name: '產生復原碼' }).click();
  await expect(page.getByText('請立即妥善保存', { exact: false })).toBeVisible();
});

test('recovery codes are confirmed with a passkey in the same click', async ({ authedPage: page, testUser }) => {
  const { cdp, authenticatorId } = await addAuthenticator(page);
  await openSecuritySettings(page);
  await add(page).click();
  await expect.poll(() => countE2EPasskeys(testUser.id)).toBe(1);
  await ageE2ELogins(testUser.id);

  // 取消或沒有通過時，說明原因並提供重新登入，不顯示瀏覽器的英文訊息。
  await cdp.send('WebAuthn.setUserVerified', { authenticatorId, isUserVerified: false });
  await page.getByRole('button', { name: '產生復原碼' }).click();
  await expect(page.getByRole('alert').filter({ hasText: '沒有完成確認' })).toBeVisible();
  await expect(page.getByRole('button', { name: '重新登入' })).toBeEnabled();

  await cdp.send('WebAuthn.setUserVerified', { authenticatorId, isUserVerified: true });
  await page.getByRole('button', { name: '產生復原碼' }).click();
  await expect(page.getByText('請立即妥善保存', { exact: false })).toBeVisible();
  await expect(page.getByRole('button', { name: '重新登入' })).toHaveCount(0);
});

// 沒有 Google 也沒有 Passkey 的人，登入頁沒有他能用的方式，不能請他重新登入。
for (const action of ['產生復原碼', '刪除我的帳號']) {
  test(`someone without any sign-in method is asked to add a passkey first: ${action}`, async ({ authedPage: page, testUser }) => {
    await addAuthenticator(page);
    await ageE2ELogins(testUser.id);
    await openSecuritySettings(page);
    await page.getByRole('button', { name: action }).click();
    if (action === '刪除我的帳號') {
      const dialog = page.getByRole('dialog');
      await dialog.getByRole('textbox').fill(testUser.email);
      await dialog.getByRole('button', { name: '永久刪除帳號' }).click();
    }
    await expect(page.locator('main, [role=dialog]').getByRole('alert').first()).toContainText('請先在帳號設定新增 Passkey');
    await expect(page.getByRole('button', { name: '重新登入' })).toHaveCount(0);
  });
}
