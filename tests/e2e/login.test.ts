// tests/e2e/login.test.ts — 登入流程（issue #264）
//
// 密碼登入已停用，正式登入只能透過 Google／
// Passkey，無法在 CI 中以真實第三方憑證重現。這裡改驗證兩段可重現、
// 不依賴正式環境憑證的行為：
//   1. 未登入造訪受保護頁面會被導向 /login（requireServerAuth 的守門邏輯）。
//   2. /login 頁面本身渲染正確（標題、說明文字、可用的登入方式）。
// 已登入後可存取頁面的情境由 dashboard.test.ts 等其他 spec 覆蓋
// （透過 tests/e2e/support/testUser.ts 注入可重現的測試 session）。
import { test, expect } from './support/fixtures';
import { forceTheme } from './support/theme';

test.describe('login', () => {
  // 這組用路由模擬認證服務。WebKit 的頁面攔截抓不到 Service Worker 發出的 fetch。
  test.use({ serviceWorkers: 'block' });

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
    await expect(page.getByText('登入後繼續記帳')).toBeVisible();
    // Passkey 登入在未設定 Google 的測試環境下必定渲染。
    await expect(page.getByRole('button', { name: '使用 Passkey 登入' })).toBeVisible();
  });

  test('Apple uses the server authorization URL and preserves the allowed return path', async ({ page, testUser }) => {
    const returnTo = '/settings/account?open=security';
    const authorizationURL = 'https://appleid.apple.com/auth/authorize?state=mock-state';
    await page.route('**/api/config', route => route.fulfill({ json: { appleWebEnabled: true } }));
    await page.route('**/api/auth/apple/start', async route => {
      expect(route.request().postDataJSON().returnTo).toBe(returnTo);
      expect(route.request().postDataJSON()).not.toHaveProperty('renew');
      await route.fulfill({ json: { url: authorizationURL } });
    });
    await page.route(url => url.href === authorizationURL, route => route.fulfill({ body: 'Apple authorization fixture' }));

    await page.goto('/login?' + new URLSearchParams({ returnTo }));
    const button = page.getByRole('button', { name: '使用 Apple 登入' });
    await expect(button.locator('img[src="/icons/apple-sign-in-black.png"]')).toHaveJSProperty('naturalWidth', 640);
    await button.click();
    await expect(page).toHaveURL(authorizationURL);
  });

  test('Apple cancellation restores the login page without leaving a stale error URL', async ({ page, testUser }) => {
    await page.route('**/api/config', route => route.fulfill({ json: { appleWebEnabled: false } }));
    await page.goto('/login?' + new URLSearchParams({ appleError: 'cancelled', returnTo: '/settings/account?open=security' }));
    await expect(page.getByRole('alert').filter({ hasText: '已取消 Apple 登入' })).toBeVisible();
    await expect(page).toHaveURL(url => !url.searchParams.has('appleError') && url.searchParams.get('returnTo') === '/settings/account?open=security');
    await expect(page.getByRole('button', { name: '使用 Apple 登入' })).toHaveCount(0);
  });

  test('Apple settings use the link start endpoint and support callback feedback', async ({ authedPage }) => {
    const authorizationURL = 'https://appleid.apple.com/auth/authorize?state=link-fixture';
    await authedPage.route('**/api/config', route => route.fulfill({ json: { appleWebEnabled: true } }));
    await authedPage.route('**/api/account/link-apple/start', async route => {
      expect(route.request().method()).toBe('POST');
      expect(route.request().postDataJSON()).toEqual({});
      await route.fulfill({ json: { url: authorizationURL } });
    });
    await authedPage.route(url => url.href === authorizationURL, route => route.fulfill({ body: 'Apple link fixture' }));

    await authedPage.goto('/settings/account?open=security');
    await authedPage.getByRole('button', { name: '連結 Apple' }).click();
    await expect(authedPage).toHaveURL(authorizationURL);
    await authedPage.goto('/settings/account?open=security&appleLinked=1');
    await expect(authedPage.getByRole('status').filter({ hasText: '已連結 Apple 帳號。' })).toBeVisible();
    await expect(authedPage).toHaveURL(url => !url.searchParams.has('appleLinked'));
  });

  test('Apple unlink requests identity confirmation and carries the renewal intent', async ({ authedPage }) => {
    const returnTo = '/settings/account?open=security';
    const authorizationURL = 'https://appleid.apple.com/auth/authorize?state=renew-fixture';
    await authedPage.route('**/api/config', route => route.fulfill({ json: { appleWebEnabled: true } }));
    await authedPage.route('**/api/auth/me', async route => {
      const response = await route.fetch();
      const data = await response.json();
      await route.fulfill({ response, json: { ...data, user: { ...data.user, appleLinked: true } } });
    });
    await authedPage.route('**/api/account/passkeys', route => route.fulfill({
      json: { passkeys: [{ id: 'fixture-passkey', deviceName: 'Test device' }] },
    }));
    await authedPage.route('**/api/account/unlink-apple', route => route.fulfill({
      status: 403, json: { reauthRequired: true },
    }));
    await authedPage.route('**/api/account/passkey/challenge', route => route.fulfill({ json: { reauth: 'login' } }));
    await authedPage.route('**/api/auth/apple/start', async route => {
      expect(route.request().postDataJSON()).toMatchObject({ renew: true, returnTo });
      await route.fulfill({ json: { url: authorizationURL } });
    });
    await authedPage.route(url => url.href === authorizationURL, route => route.fulfill({ body: 'Apple renewal fixture' }));

    await authedPage.goto(returnTo);
    await authedPage.getByRole('button', { name: '解除綁定' }).click();
    const dialog = authedPage.getByRole('dialog', { name: '解除 Apple 連結？' });
    await dialog.getByRole('button', { name: '解除綁定' }).click();
    await dialog.getByRole('button', { name: '重新登入' }).click();
    await expect(authedPage).toHaveURL(url => url.searchParams.get('renew') === '1' && url.searchParams.get('returnTo') === returnTo);
    await authedPage.getByRole('button', { name: '使用 Apple 登入' }).click();
    await expect(authedPage).toHaveURL(authorizationURL);
  });

  test('native-only Apple stays protected and a disabled legacy link can be removed', async ({ authedPage }) => {
    let nativeEnabled = true;
    await authedPage.route('**/api/config', route => route.fulfill({
      json: { appleEnabled: nativeEnabled, appleWebEnabled: false },
    }));
    await authedPage.route('**/api/auth/me', async route => {
      const response = await route.fetch();
      const data = await response.json();
      await route.fulfill({ response, json: { ...data, user: { ...data.user, appleLinked: true, googleLinked: false } } });
    });
    await authedPage.route('**/api/account/passkeys', route => route.fulfill({ json: { passkeys: [] } }));
    await authedPage.route('**/api/account/unlink-apple', route => route.fulfill({ json: { success: true } }));

    await authedPage.goto('/settings/account?open=security');
    await expect(authedPage.getByText('已連結，可在支援 Apple 登入的 App 上使用。')).toBeVisible();
    await authedPage.getByRole('button', { name: '解除綁定' }).click();
    const dialog = authedPage.getByRole('dialog', { name: '解除 Apple 連結？' });
    await expect(dialog).toContainText('Apple 是你唯一的登入方式。');
    await expect(dialog.getByRole('button', { name: '解除綁定' })).toHaveCount(0);

    nativeEnabled = false;
    await authedPage.reload();
    await expect(authedPage.getByText('Apple 帳號仍已連結。此服務目前未開放 Apple 登入。')).toBeVisible();
    await authedPage.getByRole('button', { name: '解除綁定' }).click();
    await dialog.getByRole('button', { name: '解除綁定' }).click();
    await expect(dialog).toBeHidden();
    await expect(authedPage.getByText('已解除 Apple 連結。')).toBeVisible();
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
    await page.getByRole('link', { name: '登入網頁版', exact: true }).click();
    await expect(page).toHaveURL(/\/login$/);
    const failure = page.getByRole('alert').filter({ hasText: '登入方式沒有全部載入' });
    await expect(failure).toBeVisible();
    await page.getByRole('button', { name: '使用 Passkey 登入' }).click();
    await expect(page.getByRole('alert').filter({ hasText: challengeError })).toBeVisible();
    await expect(page.locator('.splash-overlay')).toHaveCount(0);

    configAvailable = true;
    await page.getByRole('button', { name: '再試一次' }).click();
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
    await expect(page.getByRole('link', { name: '登入', exact: true })).toBeVisible();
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

test('real screenshots switch with the keyboard and work with reduced motion', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await page.setViewportSize({ width: 320, height: 740 });
  await page.goto('/');
  const home = page.getByRole('radio', { name: '首頁' });
  await expect(home).toBeChecked();
  const shot = (name: string) => page.getByRole('img', { name: `手機上的「${name}」畫面，示範資料` });
  await shot('首頁').scrollIntoViewIfNeeded();
  await expect(shot('首頁')).toBeVisible();
  await expect.poll(() => shot('首頁').evaluate((image: HTMLImageElement) => image.naturalWidth)).toBeGreaterThan(0);
  await home.focus();
  await page.keyboard.press('ArrowRight');
  await expect(page.getByRole('radio', { name: '交易' })).toBeChecked();
  await expect(shot('交易')).toBeVisible();
  await expect(shot('首頁')).toHaveCount(0);
  await page.keyboard.press('ArrowRight');
  await expect(shot('記一筆')).toBeVisible();
  await expect(page.getByText('金額可以直接打算式', { exact: false })).toBeVisible();
  expect(await page.locator('html').evaluate(el => el.scrollWidth <= el.clientWidth)).toBe(true);
});

test('the introduction page only downloads the screenshots it shows', async ({ page }) => {
  await forceTheme(page, 'dark');
  await page.setViewportSize({ width: 390, height: 844 });
  const images: string[] = [];
  page.on('request', request => { if (request.url().includes('.webp')) images.push(new URL(request.url()).pathname.split('/').at(-1)!.split('.')[0]); });
  await page.goto('/', { waitUntil: 'networkidle' });
  expect(images).toEqual(['home-phone-dark']);
});

test('someone who is signed in goes straight to the ledger', async ({ authedPage }) => {
  await authedPage.goto('/');
  await expect(authedPage).toHaveURL(/\/dashboard$/);
});
