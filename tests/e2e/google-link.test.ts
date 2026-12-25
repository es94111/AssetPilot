// tests/e2e/google-link.test.ts — 帳號設定的 Google 綁定
//
// 測試環境連不到 Google，所以換成假的授權元件，確認網頁自己的流程：
// 用綁定專用的 state 開啟授權視窗，再把授權碼送到伺服器。伺服器的檢查由 Go 測試覆蓋。
import type { Page } from '@playwright/test';
import { test, expect } from './support/fixtures';

const component = (result: string) => `window.google = { accounts: { oauth2: { initCodeClient: (options) => ({
  requestCode: () => { window.googleOptions = JSON.parse(JSON.stringify(options)); ${result} },
}) } } };`;

async function openSecuritySettings(page: Page) {
  await page.goto('/settings/account');
  await expect(page.getByRole('heading', { name: '登入方式', exact: true })).toBeVisible();
}

test.beforeEach(async ({ authedPage: page }) => {
  await page.route('**/api/config', route => route.fulfill({
    json: { googleClientId: 'e2e-client', googleCodeFlow: true, turnstileSiteKey: null },
  }));
});

test('linking Google sends the code with a state issued for linking', async ({ authedPage: page }) => {
  await page.route('https://accounts.google.com/**', route => route.fulfill({
    contentType: 'text/javascript', body: component(`options.callback({ code: 'e2e-code', state: options.state });`),
  }));
  let sent: unknown;
  await page.route('**/api/account/link-google', route => {
    sent = route.request().postDataJSON();
    return route.fulfill({ json: { success: true, avatarUrl: '' } });
  });
  const stateResponse = page.waitForResponse(response => new URL(response.url()).pathname === '/api/auth/google/state');

  await openSecuritySettings(page);
  await page.getByRole('button', { name: '綁定 Google 帳號' }).click();
  await expect(page.getByText('Google 帳號已綁定', { exact: true })).toBeVisible();

  const issued = await stateResponse;
  expect(new URL(issued.url()).search).toBe('?purpose=link');
  expect(issued.status()).toBe(200);
  const { state } = await issued.json();
  const origin = new URL(page.url()).origin;
  expect(sent).toEqual({ code: 'e2e-code', state, redirect_uri: origin });
  expect(await page.evaluate(() => (window as any).googleOptions)).toMatchObject({
    client_id: 'e2e-client', ux_mode: 'popup', redirect_uri: origin, state,
  });
  // 綁定之後說明怎麼更換，並改成可以解除。
  await expect(page.getByText('要換成另一個 Google 帳號時，請先解除綁定', { exact: false })).toBeVisible();
  await expect(page.getByRole('button', { name: '解除綁定' })).toBeVisible();
});

test('closing the Google window leaves the account unlinked', async ({ authedPage: page }) => {
  await page.route('https://accounts.google.com/**', route => route.fulfill({
    contentType: 'text/javascript', body: component(`options.error_callback({ type: 'popup_closed', message: 'Popup window closed' });`),
  }));
  let calls = 0;
  await page.route('**/api/account/link-google', route => { calls += 1; return route.abort(); });

  await openSecuritySettings(page);
  await page.getByRole('button', { name: '綁定 Google 帳號' }).click();
  await expect(page.getByRole('alert').filter({ hasText: 'Google 登入已取消' })).toBeVisible();
  await expect(page.getByRole('button', { name: '綁定 Google 帳號' })).toBeEnabled();
  expect(calls).toBe(0);
});
