// tests/e2e/login.test.ts — 登入流程（issue #264）
//
// 密碼登入已停用（app/api/auth/login/route.ts），正式登入只能透過 Google／
// Apple／Passkey，無法在 CI 中以真實第三方憑證重現。這裡改驗證兩段可重現、
// 不依賴正式環境憑證的行為：
//   1. 未登入造訪受保護頁面會被導向 /login（requireServerAuth 的守門邏輯）。
//   2. /login 頁面本身渲染正確（標題、說明文字、可用的登入方式）。
// 已登入後可存取頁面的情境由 dashboard.test.ts 等其他 spec 覆蓋
// （透過 tests/e2e/support/testUser.ts 注入可重現的測試 session）。
import { test, expect } from './support/fixtures';

test.describe('login', () => {
  test('unauthenticated users are redirected to /login', async ({ page, testUser }) => {
    await page.goto('/dashboard');
    await expect(page).toHaveURL(/\/login(\?.*)?$/);
  });

  test('login page renders available sign-in methods at request time', async ({ page, testUser }) => {
    // Docker supplies the Google and Turnstile settings after the build, so the page
    // asks the running server on every visit instead of baking them into the HTML.
    const config = page.waitForResponse(response => new URL(response.url()).pathname === '/api/config');
    await page.goto('/login');
    expect((await config).status()).toBe(200);
    await expect(page.getByRole('heading', { name: 'AssetPilot' })).toBeVisible();
    await expect(page.getByText('歡迎回來，請登入您的帳號')).toBeVisible();
    // Passkey 登入在未設定 Google 的測試環境下必定渲染。
    await expect(page.getByRole('button', { name: '使用 Passkey 登入' })).toBeVisible();
  });

  test('Passkey still works when the login settings cannot be loaded', async ({ page, testUser }) => {
    let configAvailable = false;
    await page.route('**/api/config', route => configAvailable
      ? route.fulfill({ json: { googleClientId: 'e2e-client', googleCodeFlow: true, turnstileSiteKey: null } })
      : route.fulfill({ status: 503, json: {} }));
    await page.route('https://accounts.google.com/**', route => route.fulfill({ contentType: 'text/javascript', body: '' }));
    const challengeError = '測試用的 Passkey 驗證回應';
    await page.route('**/api/auth/passkey/challenge', route => route.fulfill({
      status: 503,
      json: { error: challengeError },
    }));

    await page.goto('/');
    await page.getByRole('link', { name: '開始使用', exact: true }).click();
    await expect(page).toHaveURL(/\/login$/);
    const failure = page.getByRole('alert').filter({ hasText: '無法載入登入設定' });
    await expect(failure).toBeVisible();
    await page.getByRole('button', { name: '使用 Passkey 登入' }).click();
    await expect(page.getByRole('alert').filter({ hasText: challengeError })).toBeVisible();
    await expect(page.locator('.splash-overlay')).toHaveCount(0);

    configAvailable = true;
    await failure.getByRole('button', { name: '重試' }).click();
    await expect(failure).toHaveCount(0);
    await expect(page.getByRole('button', { name: /Google/ })).toBeVisible();
  });
});

for (const language of ['en', 'zh-CN']) {
  test(`public pages use Traditional Chinese with legacy locale ${language}`, async ({ page, baseURL, testUser }) => {
    await page.context().setExtraHTTPHeaders({ 'Accept-Language': language });
    await page.context().addCookies([{ name: 'locale', value: language, url: baseURL }]);

    await page.goto('/');
    await expect(page.locator('html')).toHaveAttribute('lang', 'zh-TW');
    await expect(page.getByRole('link', { name: '立即登入' })).toBeVisible();
    await expect(page.getByRole('combobox', { name: '語言' })).toHaveCount(0);

    for (const [link, route] of [
      ['隱私權政策', '/privacy'],
      ['服務條款', '/terms'],
      ['API 使用與授權', '/api-credits'],
    ]) {
      await page.getByRole('link', { name: link, exact: true }).click();
      await expect(page).toHaveURL(new RegExp(`${route}$`));
      await expect(page.getByRole('heading', { name: link })).toBeVisible();
      await expect(page.locator('html')).toHaveAttribute('lang', 'zh-TW');
      await expect(page.getByRole('combobox', { name: '語言' })).toHaveCount(0);
      if (route === '/api-credits') {
        await expect(page.getByRole('heading', { name: 'Resend' })).toBeVisible();
        await expect(page.getByRole('heading', { name: /SMTP/ })).toBeVisible();
        await expect(page.getByText(/ZSend/)).toHaveCount(0);
      }
      await page.goBack();
    }
  });
}

test('legacy locale endpoints keep their response and canonicalize supported values', async ({ authedPage, baseURL }) => {
  for (const route of ['/api/i18n/locale', '/api/account/settings/language']) {
    const request = authedPage.request;
    const headers = { Origin: baseURL! };
    const response = await request.post(route, { data: { locale: 'en' }, headers });
    expect(response.status()).toBe(200);
    expect(await response.json()).toEqual({ ok: true, locale: 'zh-TW' });
    expect(response.headers()['set-cookie']).toContain('locale=zh-TW');

    const invalid = await request.post(route, { data: { locale: 'ja' }, headers });
    expect(invalid.status()).toBe(400);
  }
});

test('version history requires an authenticated session', async ({ request, authedPage }) => {
  const stale = await request.get('/api/changelog?local=1', {
    headers: { Cookie: 'authToken=invalid-session' },
  });
  expect(stale.status()).toBe(401);

  const current = await authedPage.request.get('/api/changelog?local=1');
  expect(current.status()).toBe(200);
  expect((await current.json()).currentVersion).toMatch(/^\d+\.\d+\.\d+$/);
});

test('sample ledger switches pages with the keyboard and works with reduced motion', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await page.setViewportSize({ width: 320, height: 740 });
  await page.goto('/');
  const cash = page.getByRole('radio', { name: '收支' });
  await expect(cash).toBeChecked();
  await expect(page.getByRole('heading', { name: '本月結餘' })).toBeVisible();
  await cash.focus();
  await page.keyboard.press('ArrowRight');
  await expect(page.getByRole('radio', { name: '預算' })).toBeChecked();
  await expect(page.getByRole('heading', { name: '餐飲預算剩餘' })).toBeVisible();
  await page.keyboard.press('ArrowRight');
  await expect(page.getByRole('heading', { name: '未實現損益' })).toBeVisible();
  expect(await page.locator('html').evaluate(el => el.scrollWidth <= el.clientWidth)).toBe(true);
});
