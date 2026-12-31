// tests/e2e/entry.test.ts — 登入前的流程：錯誤說明、首次設定、救回帳號、App 轉接與授權頁
//
// Passkey 用 Chromium 的虛擬驗證器。救回帳號與授權頁的拒絕畫面連到真的伺服器；
// 首次設定需要空的資料庫，伺服器的部分由 Go 測試覆蓋，這裡用假的回應測畫面。
import type { Page } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { query } from './support/db';
import { test, expect } from './support/fixtures';
import { addAuthenticator } from './support/reauth';
import { countE2EPasskeys } from './support/testUser';

const GOOGLE = { googleClientId: 'e2e-client', googleCodeFlow: true, turnstileSiteKey: null, oauthRegistrationEnabled: true, publicRegistration: false, allowlistEnabled: true };
const CHALLENGE = { key: 'k', challenge: 'dGVzdC1jaGFsbGVuZ2U', user: { id: 'u', name: 'a@b.co', displayName: 'a@b.co' } };

test('account deletion has a public request route without downloading the app', async ({ page, testUser }) => {
  await page.goto('/account-deletion');
  await expect(page.getByRole('heading', { name: '刪除 AssetPilot 帳號' })).toBeVisible();
  await expect(page.getByRole('link', { name: '前往帳號設定' })).toHaveAttribute('href', '/settings/account');
  await expect(page.getByRole('link', { name: '寄信提出刪除請求' })).toHaveAttribute('href', /^mailto:assetpilot@shao\.one\?/);
});

type Reply = { status: number; error: string } | 'popup_closed' | 'popup_failed_to_open';

/** 有 Google 登入的網站。Google 視窗與伺服器的回答由測試決定。 */
async function withGoogle(page: Page, reply: Reply) {
  const window = typeof reply === 'string'
    ? `options.error_callback({ type: '${reply}', message: 'English' })`
    : `options.callback({ code: 'e2e-code' })`;
  await page.route('**/api/config', route => route.fulfill({ json: GOOGLE }));
  await page.route('https://accounts.google.com/**', route => route.fulfill({
    contentType: 'text/javascript',
    body: `window.google = { accounts: { oauth2: { initCodeClient: (options) => ({ requestCode: () => ${window} }) } } };`,
  }));
  if (typeof reply !== 'string') {
    await page.route('**/api/auth/google', route => route.fulfill({ status: reply.status, json: { error: reply.error } }));
  }
}

const problem = (page: Page, text: string) => page.getByRole('alert').filter({ hasText: text });

test.describe('login problems say what happened and what to do', () => {
  const cases: [name: string, reply: Reply, title: string, hint: string][] = [
    ['closed registration', { status: 403, error: '目前已關閉第三方服務註冊，請聯絡管理員開放第三方登入' }, '這裡目前不開放新帳號', '請使用原本的登入方式'],
    ['an email that is not allowed', { status: 403, error: '此 Email 未被管理員允許註冊' }, '這個信箱還不能註冊', '請使用管理員已允許的信箱'],
    ['another Google account', { status: 403, error: '這個信箱的帳號已連結另一個 Google 帳號，請用原本的 Google 帳號或 Passkey 登入，再到「帳號設定」更換。' }, '這個信箱連結的是另一個 Google 帳號', '用 Passkey 登入'],
    ['a disabled account', { status: 403, error: '帳號已停用，請聯繫管理員' }, '這個帳號被停用了', '停用期間無法登入'],
    ['a stale window', { status: 400, error: 'state_mismatch' }, 'Google 登入放太久了', '再按一次'],
    ['a closed window', 'popup_closed', 'Google 登入已取消', '再按一次'],
    ['a blocked window', 'popup_failed_to_open', 'Google 視窗沒有打開', '允許這個網站開啟視窗'],
  ];
  for (const [name, reply, title, hint] of cases) {
    test(`Google: ${name}`, async ({ page, testUser }) => {
      await withGoogle(page, reply);
      await page.goto('/login');
      await page.getByRole('button', { name: '使用 Google 登入' }).click();
      await expect(problem(page, title)).toContainText(hint);
      await expect(page.getByRole('button', { name: '使用 Google 登入' })).toBeEnabled();
    });
  }

  test('Passkey: cancelled, no https and an old browser are different problems', async ({ page, testUser }) => {
    await page.goto('/login');
    const passkey = page.getByRole('button', { name: '使用 Passkey 登入' });
    await expect(passkey).toBeEnabled();
    await page.evaluate(() => { navigator.credentials.get = () => Promise.reject(new DOMException('', 'NotAllowedError')); });
    await passkey.click();
    await expect(problem(page, 'Passkey 登入沒有完成')).toContainText('登不進去？');
    await page.evaluate(() => { delete (window as any).PublicKeyCredential; });
    await passkey.click();
    await expect(problem(page, '這個瀏覽器不支援 Passkey')).toBeVisible();
    await page.evaluate(() => Object.defineProperty(window, 'isSecureContext', { value: false }));
    await passkey.click();
    await expect(problem(page, '這個網址不能用 Passkey')).toContainText('https://');
  });

  test('only Passkey is offered when Google and Apple are disabled', async ({ page, testUser }) => {
    await page.goto('/login');
    await expect(page.getByText('目前可使用 Passkey 登入。')).toBeVisible();
    await expect(page.getByRole('main').getByRole('button')).toHaveText(['使用 Passkey 登入']);
    await page.getByText('登不進去？', { exact: true }).click();
    await expect(page.getByRole('link', { name: '用復原碼救回帳號' })).toBeVisible();
    await expect(page.getByText(/看得到你登入失敗的紀錄/)).toHaveCount(0);
    await withGoogle(page, 'popup_closed');
    await page.reload();
    await expect(page.getByRole('main').getByRole('button')).toHaveText(['使用 Passkey 登入', '使用 Google 登入']);
  });

  test('the reason for signing in is shown, and foreign addresses are ignored', async ({ page, testUser }) => {
    const open = (target: string) => page.goto(`/login?returnTo=${encodeURIComponent(target)}`);
    await open(`/settings/ledgers?invite=${'a'.repeat(64)}`);
    await expect(page.getByText('登入後就能打開共用帳本的邀請')).toBeVisible();
    await open('/oauth/authorize?client_id=x');
    await expect(page.getByText('登入後繼續連接 AI 工具')).toBeVisible();
    await open('https://evil.example/');
    await expect(page.getByText('登入後繼續記帳')).toBeVisible();
  });
});

test('an account is recovered, the summary is shown and the new passkey signs in', async ({ page, testUser, baseURL }) => {
  const issued = await page.request.post('/api/account/recovery-codes', { data: {}, headers: { Cookie: `authToken=${testUser.token}`, Origin: baseURL! } });
  expect(issued.status()).toBe(200);
  const { codes } = await issued.json() as { codes: string[] };
  await query('UPDATE users SET google_id = $2 WHERE id = $1', [testUser.id, `google-${testUser.id}`]);
  await page.context().clearCookies();
  await addAuthenticator(page);

  await page.goto('/login');
  await page.getByText('登不進去？', { exact: true }).click();
  await page.getByRole('link', { name: '用復原碼救回帳號' }).click();
  await expect(page.getByText('第 1 步，共 2 步')).toBeVisible();
  await page.getByLabel('帳號的信箱').fill(testUser.email);
  const code = page.getByRole('textbox', { name: '復原碼' });
  await code.fill('AAAA-BBBB-CCCC-DDDD-EEEE-FFFF-GGGG-HHHH');
  await page.getByRole('button', { name: '驗證復原碼' }).click();
  await expect(problem(page, '信箱或復原碼不正確')).toBeVisible();
  await expect(code).toHaveAccessibleDescription(/信箱或復原碼不正確/);
  await code.fill(codes[0].toLowerCase());
  await page.getByRole('button', { name: '驗證復原碼' }).click();

  // 送出以前先寫清楚會發生什麼事，預設移除其他 Passkey。
  await expect(page.getByRole('heading', { name: '建立新的 Passkey', level: 1 })).toBeFocused();
  await expect(page.getByText('第 2 步，共 2 步')).toBeVisible();
  await expect(page.getByText('所有裝置都會登出', { exact: false })).toBeVisible();
  await expect(page.getByRole('checkbox', { name: /移除其他的 Passkey/ })).toBeChecked();
  await page.getByRole('button', { name: '建立 Passkey，救回帳號' }).click();

  await expect(page.getByRole('heading', { name: '帳號救回來了' })).toBeVisible();
  await expect(page.getByRole('listitem')).toContainText(['其他裝置都已經登出', '已解除 Google 連結', '舊的復原碼已經全部失效']);
  expect(await countE2EPasskeys(testUser.id)).toBe(1);
  await page.getByRole('button', { name: '回到我的帳本' }).click();
  await expect(page).toHaveURL(/\/dashboard$/);
  await page.waitForLoadState('networkidle'); // 還在讀取的 API 收到 401 會自己轉去登入頁，和下面的換頁撞在一起

  await page.context().clearCookies();
  await page.goto(`/login?returnTo=${encodeURIComponent('/settings/account?open=security')}`);
  await page.getByRole('button', { name: '使用 Passkey 登入' }).click();
  await expect(page).toHaveURL(`${baseURL}/settings/account?open=security`);
});

test('recovery does not claim to have failed when the last answer is lost', async ({ page, testUser }) => {
  await addAuthenticator(page);
  await page.route('**/api/auth/recovery/verify', route => route.fulfill({ json: { success: true } }));
  await page.route('**/api/auth/recovery/challenge', route => route.fulfill({ json: CHALLENGE }));
  await page.route('**/api/auth/recovery/complete', route => route.abort());
  await page.goto('/login/recovery');
  await page.getByLabel('帳號的信箱').fill('a@b.co');
  await page.getByRole('textbox', { name: '復原碼' }).fill('x');
  await page.getByRole('button', { name: '驗證復原碼' }).click();
  await page.getByRole('button', { name: '建立 Passkey，救回帳號' }).click();
  await expect(problem(page, '沒有收到回應，可能已經完成了')).toBeVisible();
  await expect(page.getByRole('link', { name: '用 Passkey 登入看看' })).toHaveAttribute('href', '/login');

  // 超過 10 分鐘時回到第一步，並說明復原碼還沒有用掉。
  await page.route('**/api/auth/recovery/challenge', route => route.fulfill({ status: 401, json: { error: '復原工作階段已失效' } }));
  await page.getByRole('button', { name: '建立 Passkey，救回帳號' }).click();
  await expect(page.getByText('第 1 步，共 2 步')).toBeVisible();
  await expect(problem(page, '超過 10 分鐘了')).toContainText('還沒有用掉');
});

test('first-time setup goes one step at a time and keeps what was typed', async ({ page }) => {
  await addAuthenticator(page);
  await page.route('**/api/setup/status', route => route.fulfill({ json: { required: true, tokenActive: true } }));
  let tokenOk = false;
  const sent: any[] = [];
  await page.route('**/api/setup/passkey/challenge', route => {
    sent.push(route.request().postDataJSON());
    return tokenOk ? route.fulfill({ json: CHALLENGE }) : route.fulfill({ status: 401, json: { error: '初始化憑證不正確或已失效' } });
  });
  await page.route('**/api/setup/passkey/register', route => {
    sent.push(route.request().postDataJSON());
    return route.fulfill({ json: { user: {} } });
  });
  const next = page.getByRole('button', { name: '下一步' });

  // 還沒設定的網站，從登入頁會自動轉過來。
  await page.goto('/login');
  await expect(page).toHaveURL(/\/setup$/);
  await expect(page.getByText('第 1 步，共 3 步')).toBeVisible();
  await expect(page.getByText('docker compose logs assetpilot')).toBeVisible();
  await page.getByLabel('初始化憑證').fill(' ap-setup-wrong ');
  await page.keyboard.press('Enter');

  await expect(page.getByRole('heading', { name: '你是第一位管理員' })).toBeFocused();
  await next.click();
  await expect(problem(page, '請輸入正確的信箱')).toBeVisible();
  await page.getByLabel('電子信箱').fill('a@b.co');
  await page.getByLabel('顯示名稱').fill('小明');
  await next.click();
  await expect(page.getByText('第 3 步，共 3 步')).toBeVisible();
  await page.getByRole('button', { name: '建立管理員' }).click();

  // 憑證不對時回到第一步，其他欄位留著。
  await expect(problem(page, '憑證不正確或已經失效')).toBeVisible();
  tokenOk = true;
  await page.getByLabel('初始化憑證').fill('ap-setup-right');
  await next.click();
  await expect(page.getByLabel('電子信箱')).toHaveValue('a@b.co');
  await next.click();
  await page.getByRole('button', { name: '建立管理員' }).click();
  await expect(page.getByRole('heading', { name: '設定好了' })).toBeVisible();
  await expect(page.getByRole('button', { name: '去存好復原碼' })).toBeVisible();
  expect(sent[0]).toEqual({ token: 'ap-setup-wrong', email: 'a@b.co', displayName: '小明' });
  expect(sent.at(-1)).toMatchObject({ token: 'ap-setup-right', challengeKey: 'k', email: 'a@b.co', displayName: '小明', deviceName: '' });
});

for (const reducedMotion of ['no-preference', 'reduce'] as const) {
  test(`換一步時飛機飛到下一站、內容淡入，剛打開不動（${reducedMotion}）`, async ({ page }) => {
    await page.emulateMedia({ reducedMotion });
    await page.addInitScript(() => {
      const seen: string[] = [];
      Object.assign(window, { seen });
      addEventListener('animationstart', (event) => seen.push(event.animationName));
      addEventListener('transitionend', (event) => { if (event.elapsedTime > 0.1) seen.push(event.propertyName); });
    });
    await page.route('**/api/setup/status', route => route.fulfill({ json: { required: true, tokenActive: true } }));
    const seen = () => page.evaluate(() => (window as unknown as { seen: string[] }).seen);
    const plane = page.locator('.entry-steps svg');
    await page.goto('/setup');
    await expect(page.getByText('第 1 步，共 3 步')).toBeVisible();
    const from = (await plane.boundingBox())!.x;
    expect(await seen()).not.toContain('entry-step');
    await page.getByLabel('初始化憑證').fill('ap-setup');
    await page.getByRole('button', { name: '下一步' }).click();
    // 內容還在淡入就可以打字。
    await page.getByLabel('電子信箱').fill('a@b.co');
    await expect.poll(async () => (await plane.boundingBox())!.x - from).toBeGreaterThan(100);
    if (reducedMotion === 'reduce') expect(await seen()).not.toContain('left');
    else await expect.poll(seen).toEqual(expect.arrayContaining(['entry-step', 'left']));
    await page.getByRole('button', { name: '上一步' }).click();
    await expect.poll(async () => Math.abs((await plane.boundingBox())!.x - from)).toBeLessThan(1);
  });
}

test('an expired setup token says how to get a new one, and an unreachable server is not "already set up"', async ({ page }) => {
  await page.route('**/api/setup/status', route => route.fulfill({ json: { required: true, tokenActive: false } }));
  await page.goto('/setup');
  await expect(page.getByText('這組憑證過期了')).toBeVisible();
  await expect(page.getByText('docker compose restart assetpilot')).toBeVisible();
  await page.route('**/api/setup/status', route => route.abort());
  await page.reload();
  await expect(problem(page, '連不上網站')).toBeVisible();
  await expect(page.getByText('這個網站已經設定好了')).toHaveCount(0);
});

test('the app handoff clears its secrets from the address and never signs in without an app', async ({ page }) => {
  const calls: string[] = [];
  page.on('request', request => { if (request.url().includes('/api/auth/')) calls.push(request.url()); });
  await page.goto('/app/passkey-login?turnstileToken=secret');
  await expect(problem(page, '沒辦法回到 App')).toContainText('再按一次登入');
  expect(new URL(page.url()).search).toBe('');
  expect(calls).toEqual([]);
});

// 這一頁由伺服器直接產生，沒有 React 接手。lib/earlyInputScript.ts 曾經把按鈕攔下來，按了沒有任何反應。
for (const [button, answer] of [['允許連接', 'code'], ['不允許', 'error']] as const) {
  test(`pressing ${button} takes the answer back to the AI tool`, async ({ authedPage: page, testUser }) => {
    const client = `e2e-consent-${testUser.id}`, callback = 'https://tool.example/callback';
    await query(
      `INSERT INTO mcp_oauth_clients (client_id, client_name, redirect_uris, client_id_issued_at, created_at) VALUES ($1, '測試助理', $2, $3, $3)`,
      [client, JSON.stringify([callback]), Date.now()]);
    await page.route(`${callback}*`, route => route.fulfill({ contentType: 'text/plain', body: 'ok' }));
    try {
      await page.goto(`/oauth/authorize?${new URLSearchParams({
        client_id: client, redirect_uri: callback, response_type: 'code', scope: 'mcp:read', state: 'same',
        code_challenge: 'a'.repeat(43), code_challenge_method: 'S256', resource: 'https://asset.e2e.test/api/mcp',
      })}`);
      await expect(page.getByRole('heading', { name: '讓 測試助理 看你的帳本？' })).toBeVisible();
      await page.getByRole('button', { name: button, exact: true }).click();
      await page.waitForURL(`${callback}?*`);
      const back = new URL(page.url()).searchParams;
      expect(back.get('state')).toBe('same');
      expect(back.get(answer)).toBeTruthy();
      expect([...back.keys()].filter(key => key === 'code' || key === 'error')).toEqual([answer]);
    } finally {
      await query('DELETE FROM mcp_oauth_clients WHERE client_id = $1', [client]);
    }
  });
}

test('an AI tool with an unknown return address is refused on the spot', async ({ authedPage: page, testUser }, testInfo) => {
  const client = `e2e-${testUser.id}`;
  await query(
    `INSERT INTO mcp_oauth_clients (client_id, client_name, redirect_uris, client_id_issued_at, created_at) VALUES ($1, '測試助理', '["https://tool.example/callback"]', $2, $2)`,
    [client, Date.now()]); // 太舊又沒有用過的工具會被伺服器清掉
  try {
    const url = `/oauth/authorize?client_id=${client}&redirect_uri=${encodeURIComponent('https://evil.example/')}`;
    await page.goto(url);
    await expect(page).toHaveURL(target => target.pathname === '/oauth/authorize');
    await expect(page.getByRole('heading', { name: '這次沒有連上 AI 工具' })).toBeVisible();
    await expect(page.getByText('什麼都沒有開放', { exact: false })).toBeVisible();
    await expect(page.getByRole('button')).toHaveCount(0);
    await expect(page.getByRole('link', { name: '重新登入' })).toHaveAttribute('href', `/login?returnTo=${encodeURIComponent(url)}`);
    await assertNoSeriousA11yViolations(page, testInfo, 'authorize-refused');
  } finally {
    await query('DELETE FROM mcp_oauth_clients WHERE client_id = $1', [client]);
  }
});

for (const [hour, sky] of [[6, 'dawn'], [12, 'day'], [17, 'dusk'], [22, 'night']] as const) {
  test(`the sky at ${hour} o'clock is right even before React starts`, async ({ page }) => {
    await page.route('**/_next/static/chunks/**', route => route.request().resourceType() === 'script' ? route.abort() : route.continue());
    await page.addInitScript(value => { Date.prototype.getHours = () => value; localStorage.setItem('theme', 'light'); }, hour);
    await page.goto('/offline');
    await expect(page.locator('[data-sky]')).toHaveAttribute('data-sky', sky);
  });
}
