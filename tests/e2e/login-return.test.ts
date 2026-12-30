// tests/e2e/login-return.test.ts — 登入以後回到原本要做的事。邀請連結在 invite-link.test.ts。
import { test, expect } from './support/fixtures';
import { clickFromWebmail, returnFromApple, strictLogin } from './support/foreign';

test('做重要的設定以前用 Apple 再登入一次，回到原本那一頁', async ({ page, baseURL, testUser }) => {
  await returnFromApple(page, baseURL!, testUser.token, '/settings/account?open=security');
  await expect(page).toHaveURL('/settings/account?open=security');
  await expect(page.locator('#sign-in-methods')).toBeFocused();

  await returnFromApple(page, baseURL!, testUser.token, '/settings/export');
  await expect(page).toHaveURL('/settings/export');
});

test('連結 Apple 帳號回來，看得到結果', async ({ page, baseURL, testUser }) => {
  await returnFromApple(page, baseURL!, testUser.token, '/settings/account?appleLinked=1');
  await expect(page.getByText('已連結 Apple 帳號。')).toBeVisible();
  await expect(page).toHaveURL('/settings/account');

  await returnFromApple(page, baseURL!, testUser.token, '/settings/account?appleError=wrong_account');
  await expect(page.getByRole('alert').filter({ hasText: 'Apple' })).toBeVisible();
  await expect(page).toHaveURL('/settings/account');
});

test('沒有登入就打開設定頁，登入後要回去的地方只留下認得的參數', async ({ page }) => {
  await page.goto('/settings/account?open=security&next=//evil.example');
  await expect(page).toHaveURL(`/login?returnTo=${encodeURIComponent('/settings/account?open=security')}`);
});

test('瀏覽器不說從哪裡來、那一頁又一直不認得登入時，試幾次就停在登入頁', async ({ page, baseURL, testUser }) => {
  await strictLogin(page, baseURL!, testUser.token);
  await page.addInitScript(() => Object.defineProperty(document, 'referrer', { get: () => '' }));
  await page.route('**/api/ledgers', (route) => route.fulfill({ status: 401, json: { error: '請先登入' } }));
  let visits = 0;
  page.on('framenavigated', (frame) => { if (frame === page.mainFrame() && new URL(frame.url()).pathname === '/login') visits += 1; });
  await clickFromWebmail(page, `${baseURL}/settings/ledgers`);
  await expect.poll(() => visits).toBeGreaterThanOrEqual(3);
  await page.waitForTimeout(1500);
  const settled = visits;
  await page.waitForTimeout(1500);
  expect(visits).toBe(settled);
  expect(new URL(page.url()).pathname).toBe('/login');
});
