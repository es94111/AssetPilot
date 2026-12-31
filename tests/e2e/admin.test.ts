// tests/e2e/admin.test.ts — 管理後台：首頁先說有沒有事、三種身分、危險操作的確認、沒做完時不說做好了。
import type { Page } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { query, setAdminRole } from './support/db';
import { test, expect } from './support/fixtures';
import { googleOnly } from './support/reauth';
import { createE2ETestUser, deleteE2ETestUser } from './support/testUser';

const section = (tab: string) => `/settings/admin?tab=${tab}`;
const status = (page: Page) => page.locator('[data-admin-status]');
const HOUR = 3_600_000;

/** 每一項都正常的回答。要看某一件事時，只換掉那一支。 */
async function answers(page: Page, change: Record<string, unknown> = {}) {
  const now = Date.now(), run = { id: 'r', source: 'scheduled', status: 'success', requestedAt: now - HOUR, startedAt: now - HOUR, finishedAt: now - HOUR, snapshotId: 'abc', knownGaps: 0, errorCode: null, maintenanceError: false };
  const all: Record<string, unknown> = {
    '/api/database/restic': { configured: true, settings: { enabled: true, intervalHours: 6, retentionDays: 14, minimumSnapshots: 8 }, nextRunAt: now + HOUR, lastRun: run, lastSuccess: run, secretsSealed: true },
    '/api/admin/email-providers': { primary: 'smtp', fallback: '', configured: { smtp: true, resend: false } }, '/api/admin/login-audit': { logs: [] }, '/api/admin/report-schedules': [], '/api/push/public-key': { enabled: true, publicKey: 'x' },
    '/api/admin/certs': { originCert: null, originKeyExists: false, originCa: null }, ...change,
  };
  for (const [path, reply] of Object.entries(all)) {
    await page.route((url) => url.pathname === path, (route) => (route.request().method() !== 'GET' ? route.fallback() : reply === 'fail' ? route.fulfill({ status: 500, json: { error: '內部錯誤' } }) : route.fulfill({ json: reply })));
  }
  return { run };
}

test('opening an admin link before login returns to that section after login', async ({ page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  await googleOnly(page, testUser.id);
  await page.context().clearCookies();
  await page.goto(section('users') + '&returnTo=//example.invalid');
  await expect(page).toHaveURL(url => url.pathname === '/login' && url.searchParams.get('returnTo') === section('users'));
  await page.getByRole('button', { name: /Google/ }).click();
  await expect(page.getByRole('heading', { name: '使用者與權限', exact: true })).toBeVisible();
});

test('the admin entry follows a role change without reloading the site', async ({ authedPage: page, testUser }) => {
  await page.goto('/settings');
  const home = page.locator('[data-settings="home"]');
  const entry = home.getByRole('link', { name: /^管理後台/ });
  await expect(home.getByRole('link', { name: /^帳號與安全/ })).toContainText('需要處理');
  await expect(entry).toHaveCount(0);
  await setAdminRole(testUser.id, 'readonly');
  await home.getByRole('link', { name: /^帳號與安全/ }).click();
  await expect(page).toHaveURL(/\/settings\/account$/);
  await page.goBack();
  await entry.click({ timeout: 6000 });
  await expect(status(page)).toBeVisible();
  await query('UPDATE users SET is_admin = 0 WHERE id = $1', [testUser.id]);
  const rechecked = page.waitForResponse(res => new URL(res.url()).pathname === '/api/users/me' && res.ok());
  await page.goBack();
  await rechecked;
  await expect(home).toBeVisible();
  await expect(entry).toHaveCount(0);
});

test('the admin home says whether anything needs attention before listing the sections', async ({ authedPage: page, testUser }, testInfo) => {
  await setAdminRole(testUser.id, 'super');
  await answers(page);
  await page.goto('/settings/admin');
  await expect(status(page).getByRole('heading', { name: '都正常' })).toBeVisible();
  await assertNoSeriousA11yViolations(page, testInfo, 'admin-home');

  // 有一項沒讀到，就不能說都正常。
  await answers(page, { '/api/admin/server-time': 'fail' });
  await page.getByRole('button', { name: '重新檢查' }).click();
  await page.reload();
  await expect(status(page).getByRole('heading', { name: '還不能確定都正常' })).toBeVisible();
  await page.unroute(() => true).catch(() => {});

  const now = Date.now();
  const { run } = await answers(page);
  const failed = { ...run, status: 'failed', errorCode: 'repository_unavailable' };
  await answers(page, {
    '/api/database/restic': { configured: true, settings: { enabled: true, intervalHours: 6, retentionDays: 14, minimumSnapshots: 8 }, nextRunAt: null, lastRun: failed, lastSuccess: run, secretsSealed: false },
    '/api/admin/email-providers': { primary: '', fallback: '', configured: { smtp: false, resend: false } },
    '/api/admin/server-time': { realNow: now + 5 * 60_000, offsetMs: 0, timezone: 'UTC', uptimeSeconds: 5 },
    '/api/admin/login-audit': { logs: Array.from({ length: 6 }, (_, index) => ({ id: `l${index}`, loginAt: now - index * 1000, ipAddress: '203.0.113.9', country: 'TW', loginMethod: 'passkey', device: 'Chrome', userAgent: '', email: 'a@example.com', isSuccess: false, failureReason: 'verification_failed' })) },
  });
  await page.reload();
  await expect(status(page).getByRole('heading', { name: '有 4 件事要處理' })).toBeVisible();
  for (const text of ['自動備份失敗', /伺服器時間快了/, '過去一天有 6 次登入失敗', '還沒設定寄信']) await expect(status(page).getByRole('link', { name: text })).toBeVisible();
  await status(page).getByRole('link', { name: '自動備份失敗' }).click();
  await expect(page).toHaveURL(section('backup'));
  await expect(page.getByRole('heading', { name: '備份', exact: true })).toBeVisible();
  await expect(page.getByText('無法完成 MEGA S4 備份庫操作')).toBeVisible();
  await expect(page.getByText('不會另外上鎖，知道備份密語就看得到')).toBeVisible();
});

test('a read-only admin sees every section without any button that would be refused', async ({ authedPage: page, testUser }) => {
  test.setTimeout(60_000);
  await setAdminRole(testUser.id, 'readonly');
  const refused: string[] = [];
  page.on('response', (response) => { if (response.status() === 403) refused.push(response.url()); });
  for (const tab of ['', 'users', 'signup', 'logins', 'email', 'push', 'reports', 'stocks', 'ai', 'photos', 'backup', 'audit', 'keys', 'certs', 'time']) {
    await page.goto(tab ? section(tab) : '/settings/admin');
    await expect(page.getByText('你是一般管理員')).toBeVisible();
    const main = page.locator('.ad-main');
    await expect(main.locator('[aria-busy="true"]')).toHaveCount(0);
    for (const name of [/存好/, /刪除/, /清除過期/, /匯出/, /測試/, /寄一封/, /現在更新/, /新增/, /暫停|恢復/, /換上/, /比對$/, /加密以前/, /壓縮/]) await expect(main.getByRole('button', { name }), `${tab} 不該有 ${name}`).toHaveCount(0);
    await expect(main.locator('input:not([type="search"]):not([type="date"]):not([type="radio"]), textarea')).toHaveCount(0);
  }
  await page.goto(section('users'));
  await page.getByRole('button', { name: testUser.email }).click();
  await expect(page.getByRole('dialog').getByRole('definition').filter({ hasText: /^一般管理員/ })).toBeVisible();
  await expect(page.getByRole('dialog').getByRole('button', { name: /改成|刪除/ })).toHaveCount(0);
  expect(refused).toEqual([]);
});

test('a read-only admin sees an Apple account link in the user list and details', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'readonly');
  await query('UPDATE users SET apple_id = $2 WHERE id = $1', [testUser.id, `apple-${testUser.id}`]);
  await page.goto(section('users'));

  await expect(page.getByRole('columnheader', { name: 'Apple 帳號', exact: true })).toBeVisible();
  const open = page.getByRole('button', { name: testUser.email, exact: true });
  const row = page.getByRole('row').filter({ has: open });
  await expect(row.getByRole('cell', { name: '已連結', exact: true })).toBeVisible();

  await open.click();
  const detail = page.getByRole('dialog').locator('dt:text-is("Apple 帳號") + dd');
  await expect(detail).toHaveText('已連結');
});

test('deleting a user names the person, asks for the email and never claims success without an answer', async ({ authedPage: page, testUser }, testInfo) => {
  await setAdminRole(testUser.id, 'super');
  const other = await createE2ETestUser();
  try {
    await page.goto(section('users'));
    await page.getByRole('searchbox', { name: '找信箱或名稱' }).fill(other.email);
    await page.getByRole('button', { name: other.email }).click();
    await page.getByRole('button', { name: '刪除這個使用者' }).click();
    const dialog = page.getByRole('dialog', { name: '刪除這個使用者？' });
    await expect(dialog).toContainText(other.email);
    await expect(dialog.getByRole('button', { name: '取消' })).toBeFocused();
    const go = dialog.getByRole('button', { name: '刪除使用者', exact: true });
    await expect(go).toBeDisabled();
    await dialog.getByLabel('輸入這個人的信箱').fill('someone@else.test');
    await expect(go).toBeDisabled();
    await assertNoSeriousA11yViolations(page, testInfo, 'admin-delete-user');

    // 伺服器其實做完了，回應卻沒有送到。
    await page.route(`**/api/admin/users/${other.id}`, async (route) => { await route.fetch(); await route.abort(); }, { times: 1 });
    await dialog.getByLabel('輸入這個人的信箱').fill(other.email.toUpperCase());
    await go.click();
    await expect(dialog.getByRole('alert')).toContainText('不確定有沒有做完');
    await expect(page.getByText(`已刪除 ${other.email}`)).toHaveCount(0);
    expect(await query('SELECT id FROM users WHERE id = $1', [other.id])).toEqual([]);
    // 再按一次時人已經不在，就是上一次刪好了。
    await go.click();
    await expect(dialog).toHaveCount(0);
    await expect(page.getByText(`已刪除 ${other.email}`)).toBeVisible();
  } finally {
    await deleteE2ETestUser(other.id);
  }
});

test('the last super admin is explained instead of offering buttons that fail', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  await page.route((url) => url.pathname === '/api/admin/users', (route) => route.fulfill({ json: [{ id: testUser.id, email: testUser.email, displayName: '我', createdAt: null, googleId: '', isAdmin: true, adminRole: 'super', isSuperAdmin: true }] }));
  await page.goto(section('users'));
  await page.getByRole('button', { name: testUser.email }).click();
  await expect(page.getByRole('dialog')).toContainText('這是唯一的超級管理員');
  await expect(page.getByRole('dialog').getByRole('button', { name: /改成|刪除/ })).toHaveCount(0);
});

test('settings send only what changed and warn before an address list locks the admin out', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  const sent: unknown[] = [];
  let saved = { publicRegistration: false, invitedRegistration: 'admin', allowedRegistrationEmails: [] as string[], adminIpAllowlist: [] as string[], transactionPhotoStorage: null, transactionPhotoMaxBytes: null, stockAutoUpdateEnabled: true, stockAutoUpdateIntervalMin: 10, stockAutoUpdateLastRun: 0, stockAutoUpdateLastSummary: '' };
  await page.route('**/api/admin/system-settings', (route) => {
    if (route.request().method() === 'PUT') { sent.push(route.request().postDataJSON()); saved = { ...saved, ...route.request().postDataJSON() }; }
    return route.fulfill({ json: saved });
  });
  await page.goto(section('signup'));
  const emails = page.getByLabel('可以註冊的信箱');
  await emails.fill('a@example.com\n亂寫');
  await page.getByRole('button', { name: '存好修改' }).first().click();
  await expect(page.locator('.ad-main').getByRole('alert')).toContainText('看不懂 亂寫');
  expect(sent).toEqual([]);
  await emails.fill('A@example.com, *@example.org');
  await page.getByRole('button', { name: '存好修改' }).first().click();
  await expect(page.getByText('只有名單上的 2 個信箱或網域能註冊。例外：收到超級管理員寄的帳本邀請，也能建立帳號。')).toBeVisible();
  // 照部署的設定說清楚誰能邀人，不能說錯。
  for (const [invitedRegistration, exception] of [['member', '例外：收到帳本邀請的人，也能建立帳號。'], ['none', '']] as const) {
    saved = { ...saved, invitedRegistration };
    await page.reload();
    const rule = page.getByText('只有名單上的 2 個信箱或網域能註冊。');
    await expect(rule).toBeVisible();
    await (exception ? expect(rule).toContainText(exception) : expect(rule).not.toContainText('例外'));
  }
  expect(sent).toEqual([{ allowedRegistrationEmails: ['a@example.com', '*@example.org'] }]);

  await page.getByLabel('允許的網路位址').fill('203.0.113.77');
  await page.getByRole('button', { name: '存好修改' }).nth(1).click();
  const dialog = page.getByRole('dialog', { name: '存好後，你可能進不來' });
  await expect(dialog).toContainText('203.0.113.77');
  await dialog.getByRole('button', { name: '取消' }).click();
  expect(sent).toHaveLength(1);
  await expect(page.getByLabel('允許的網路位址')).toHaveValue('203.0.113.77'); // 內容留著

  await page.goto(section('stocks'));
  await page.getByLabel('多久更新一次').fill('0');
  await page.getByRole('button', { name: '存好修改' }).click();
  await expect(page.locator('.ad-main').getByRole('alert')).toContainText('1 到 1440');
  await page.getByLabel('多久更新一次').fill('30');
  await page.getByRole('button', { name: '存好修改' }).click();
  await expect.poll(() => sent.at(-1)).toEqual({ stockAutoUpdateIntervalMin: 30 });
});

test('login records: changing a filter drops the selection, and the count confirmed is the count deleted', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  const at = Date.now() + 60_000;
  const add = (id: string, email: string, ok: number) => query(
    `INSERT INTO login_attempt_logs (id, user_id, email, login_at, ip_address, login_method, is_success, failure_reason, country) VALUES ($1, '', $2, $3, '198.51.100.9', 'passkey', $4, $5, 'TW')`, [`${testUser.id}-${id}`, email, at, ok, ok ? '' : 'account_disabled']);
  const [one, two] = [`one-${testUser.id}@e2e.test`, `two-${testUser.id}@e2e.test`];
  try {
    await add('a', one, 0); await add('b', one, 1); await add('c', two, 0);
    await page.goto(section('logins'));
    await page.getByLabel('誰', { exact: true }).selectOption(one);
    await expect(page.getByRole('row')).toHaveCount(3);
    await expect(page.getByRole('cell', { name: '失敗・帳號已停用' })).toBeVisible();
    await page.getByRole('checkbox', { name: '選取看得到的 2 筆' }).check();
    await expect(page.getByRole('region', { name: '已選 2 筆' })).toBeVisible();
    await page.getByLabel('結果').selectOption('failed');
    await expect(page.getByRole('region', { name: /^已選/ })).toHaveCount(0);
    await page.getByLabel('結果').selectOption('');
    await page.getByRole('checkbox', { name: '選取看得到的 2 筆' }).check();
    await page.getByRole('button', { name: '刪除', exact: true }).click();
    await page.getByRole('dialog', { name: '刪除 2 筆登入紀錄？' }).getByRole('button', { name: '刪除 2 筆' }).click();
    await expect(page.getByText('已刪除 2 筆登入紀錄')).toBeVisible();
    expect((await query<{ id: string }>('SELECT id FROM login_attempt_logs WHERE id LIKE $1', [`${testUser.id}-%`])).map((row) => row.id)).toEqual([`${testUser.id}-c`]);
  } finally {
    await query('DELETE FROM login_attempt_logs WHERE id LIKE $1', [`${testUser.id}-%`]);
  }
});

test('a key rotation shows the step it stopped at, and turning on a schedule needs a confirmed backup', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  const now = Date.now(), sent: any[] = [];
  const keys = {
    keyringEnabled: true, keyringErrorCode: '', expectedInstanceCount: 1, backupConfirmedAt: 0, freshInstanceCount: 1, instances: [{ id: 'abcd1234', lastSeenAt: now, keyringEnabled: true, online: true }], activeKeys: [],
    schedules: [{ purpose: 'jwt', enabled: true, paused: true, intervalDays: 90, nextRunAt: now, lastErrorCode: 'ROTATION_BATCH_FAILED', lastErrorAt: now }], readiness: [],
    rotations: [{ id: 'r', purpose: 'jwt', status: 'paused', scanned: 900, reencrypted: 640, updatedAt: now, lastErrorCode: 'ROTATION_BATCH_FAILED' }],
  };
  await page.route('**/api/admin/keyring-rotation', (route) => {
    if (route.request().method() === 'GET') return route.fulfill({ json: keys });
    sent.push([route.request().method(), route.request().postDataJSON()]);
    return route.fulfill({ json: { success: true, status: keys } });
  });
  await page.goto(section('keys'));
  const login = page.getByRole('group', { name: '登入' });
  await expect(login.locator('[aria-current="step"]')).toHaveText('換上並重新加密');
  await expect(login).toContainText('已經重新加密 640 筆');
  await expect(login).toContainText('重新加密到一半出錯');
  await login.getByRole('button', { name: '恢復：登入' }).click();
  await expect.poll(() => sent).toEqual([['POST', { purpose: 'jwt', action: 'resume' }]]);

  await page.getByRole('checkbox', { name: '自動換「照片」' }).check();
  await page.getByRole('button', { name: '存好修改' }).click();
  await expect(page.locator('.ad-main').getByRole('alert')).toContainText('先勾選確認備份');
  expect(sent).toHaveLength(1);
  await page.getByRole('checkbox', { name: /我確認資料庫備份/ }).check();
  await page.getByRole('button', { name: '存好修改' }).click();
  const dialog = page.getByRole('dialog', { name: '打開自動輪替？' });
  await expect(dialog).toContainText('照片：每 365 天');
  await expect(dialog.getByRole('button', { name: '取消' })).toBeFocused();
  await dialog.getByRole('button', { name: '打開', exact: true }).click();
  await expect.poll(() => sent[1]).toEqual(['PUT', { expectedInstanceCount: 1, backupConfirmed: true, schedules: [{ purpose: 'jwt', enabled: true, intervalDays: 90 }, { purpose: 'api-token', enabled: false, intervalDays: 365 }, { purpose: 'photo', enabled: true, intervalDays: 365 }] }]);
});

test('photo maintenance asks first, keeps going when leaving the section and reports the result', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  let finish = () => {}; let calls = 0;
  const done = new Promise<void>((resolve) => { finish = resolve; });
  await page.route('**/api/transactions/attachments/storage', (route) => route.fulfill({ json: { local: { configured: true }, s3: { configured: true, bucket: 'b' }, maxBytes: 1, encryptionEnabled: true } }));
  await page.route('**/api/admin/transaction-photos/compress', async (route) => { calls += 1; await done; await route.fulfill({ json: { scanned: 9, recompressed: 6, skipped: 2, failed: 1, bytesBefore: 9 * 1048576, bytesAfter: 4 * 1048576 } }); });
  await page.goto(section('photos'));
  await page.getByRole('button', { name: '壓縮照片' }).click();
  const dialog = page.getByRole('dialog', { name: '壓縮雲端上的照片？' });
  await expect(dialog).toContainText('不能復原');
  expect(calls).toBe(0);
  await dialog.getByRole('button', { name: '壓縮照片' }).click();
  await expect(page.getByText('離開這一頁也會繼續做完')).toBeVisible();
  const nav = page.getByRole('navigation', { name: '管理後台的分區' });
  await nav.getByRole('link', { name: '推播' }).click();
  await expect(page.getByRole('heading', { name: '推播', exact: true })).toBeVisible();
  await nav.getByRole('link', { name: '照片' }).click();
  await expect(page.getByRole('button', { name: '壓縮照片' })).toHaveAttribute('aria-disabled', 'true');
  finish();
  await expect(page.getByText('壓縮了 6 張，略過 2 張，1 張沒有成功，省下 5 MiB')).toBeVisible();
  expect(calls).toBe(1);
});

test('the audit list does not call people deleted when the user list cannot be read', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  await answers(page, { '/api/admin/users': 'fail', '/api/admin/data-audit': { data: [{ id: 'a', timestamp: Date.now(), user_id: 'user-1', role: 'super', action: 'admin.user.create', result: 'success', metadata: '{}' }], total: 1, totalPages: 1 } });
  await page.goto(section('audit'));
  await expect(page.getByText('user-1').first()).toBeVisible();
  await expect(page.getByText('已經刪除的使用者')).toHaveCount(0);
});

test('clearing stops when someone else has just changed how long records are kept', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  let days = '365', offline = false, purged = 0;
  await page.route('**/api/admin/data-audit/retention', (route) => (offline ? route.abort() : route.fulfill({ json: { retention_days: days } })));
  await page.route('**/api/admin/data-audit/purge', (route) => { purged += 1; return route.fulfill({ json: { ok: true, deleted: 3, retention_days: days, cutoff: '2026-11-01T00:00:00.000Z' } }); });
  await page.goto(section('audit'));
  const ask = page.getByRole('button', { name: '清除過期的紀錄' });
  const dialog = page.getByRole('dialog', { name: '清除過期的操作紀錄？' }), go = dialog.getByRole('button', { name: '清除過期的紀錄' });
  await ask.click();
  await expect(dialog).toContainText('刪掉超過 365 天');
  days = '30';
  await go.click();
  await expect(dialog.getByRole('alert')).toContainText('保留時間剛剛改成「30 天」');
  // 視窗上寫的還是同意時的內容，再按一次也不能照新的時間刪。
  await expect(dialog).toContainText('刪掉超過 365 天');
  await go.click();
  await expect(dialog.getByRole('alert')).toContainText('保留時間剛剛改成「30 天」');
  expect(purged).toBe(0);
  await dialog.getByRole('button', { name: '取消' }).click();
  await expect(dialog).toHaveCount(0);

  await ask.click();
  await expect(dialog).toContainText('刪掉超過 30 天');
  offline = true;
  await go.click();
  await expect(dialog.getByRole('alert')).toContainText('什麼都沒有改');
  expect(purged).toBe(0);
  offline = false;
  await go.click();
  await expect(dialog).toBeHidden();
  await expect(page.getByText('已刪除 3 筆')).toBeVisible();
  expect(purged).toBe(1);
});

test('the audit list names every kind of record and marks both kinds of failure', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  const rows = [['ledger.delete', 'success', { ledger_name: '旅行' }], ['keyring.rotation.paused', 'failure', {}, 'system'], ['export_transactions', 'cancelled', {}]] as const;
  await answers(page, { '/api/admin/data-audit': { data: rows.map(([action, result, metadata, user = ''], index) => ({ id: `a${index}`, timestamp: Date.now(), user_id: user, role: 'system', action, result, metadata })), total: rows.length, totalPages: 1 } });
  await page.goto(section('audit'));
  for (const text of ['刪除共用帳本', '金鑰輪替停止', '已取消']) await expect(page.getByText(text).first()).toBeVisible();
  await expect(page.getByText('帳本 旅行').first()).toBeVisible();
  await expect(page.getByText('已經刪除的使用者')).toHaveCount(0);
  await expect(page.getByText('失敗', { exact: true }).locator('visible=true').first()).toHaveClass(/text-danger/);
});

test('clearing expired records uses the saved period, and a private key needs a typed confirmation', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  await page.goto(section('audit'));
  const purge = page.getByRole('button', { name: '清除過期的紀錄' });
  await page.getByLabel('保留時間').selectOption({ label: '30 天' });
  await expect(purge).toBeDisabled();
  await expect(page.getByText('先把保留時間存好')).toBeVisible();
  await page.getByRole('button', { name: '放棄修改' }).click();
  await purge.click();
  await expect(page.getByRole('dialog', { name: '清除過期的操作紀錄？' })).toContainText(/刪掉超過 \d+ 天/);
  await page.keyboard.press('Escape');

  const deleted: string[] = [];
  await page.route('**/api/admin/certs**', (route) => {
    if (route.request().method() === 'DELETE') { deleted.push(new URL(route.request().url()).search); return route.fulfill({ json: { ok: true } }); }
    return route.fulfill({ json: { originCert: { validFrom: 'Jan  1 00:00:00 2026 GMT', validTo: 'Jan  1 00:00:00 2040 GMT' }, originKeyExists: true, originCa: null } });
  });
  await page.goto(section('certs'));
  await page.getByRole('button', { name: '刪除私鑰' }).click();
  const dialog = page.getByRole('dialog', { name: '刪除私鑰？' });
  await expect(dialog.getByRole('button', { name: '刪除私鑰' })).toBeDisabled();
  await dialog.getByLabel('輸入「刪除私鑰」').fill('刪除私鑰');
  await dialog.getByRole('button', { name: '刪除私鑰' }).click();
  await expect(page.getByText('已刪除私鑰，憑證還在')).toBeVisible();
  expect(deleted).toEqual(['?target=key&confirm=DELETE_ORIGIN_KEY']);
});

test('a report schedule can be added once, paused and deleted, and an uncertain save does not invite a duplicate', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  try {
    await page.goto(section('reports'));
    await page.getByRole('button', { name: '新增報表寄送' }).click();
    const form = page.getByRole('dialog', { name: '新增報表寄送' });
    await form.getByLabel('寄給誰').selectOption(testUser.id);
    await form.getByText('每週', { exact: true }).click();
    await form.getByLabel('星期幾').selectOption({ label: '星期日' });
    await form.getByLabel('幾點').fill('21:30');
    await expect(form).toContainText('每星期日 21:30 寄出');
    await page.route('**/api/admin/report-schedules', async (route) => { if (route.request().method() !== 'POST') return route.fallback(); await route.fetch(); return route.abort(); }, { times: 1 });
    await form.getByRole('button', { name: '存好' }).click();
    // 其實有存好：重讀之後認得出來，不讓人再存一份。
    await expect(form).toContainText('已經有一份一模一樣的');
    await expect(form.getByRole('button', { name: '存好' })).toBeDisabled();
    await form.getByRole('button', { name: '取消' }).click();
    expect(await query('SELECT freq, hour::int, minute::int, weekday::int FROM report_schedules WHERE user_id = $1', [testUser.id])).toEqual([{ freq: 'weekly', hour: 21, minute: 30, weekday: 0 }]);

    await page.getByRole('button', { name: testUser.email }).click();
    const sheet = page.getByRole('dialog', { name: testUser.email });
    await sheet.getByRole('button', { name: '暫停' }).click();
    await expect(sheet.getByRole('button', { name: '恢復' })).toBeVisible();
    await sheet.getByRole('button', { name: '刪除' }).click();
    const ask = page.getByRole('dialog', { name: '刪除這份報表寄送？' });
    await expect(ask).toContainText('每星期日 21:30');
    await ask.getByRole('button', { name: '刪除' }).click();
    await expect(ask).toHaveCount(0);
    expect(await query('SELECT id FROM report_schedules WHERE user_id = $1', [testUser.id])).toEqual([]);
  } finally {
    await query('DELETE FROM report_schedules WHERE user_id = $1', [testUser.id]);
  }
});

test('a failed test says the reason from the server, and saving again after a conflict keeps what the other admin changed', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  await answers(page);
  await page.route('**/api/admin/test-email', (route) => route.fulfill({ status: 500, json: { error: '寄信服務拒絕登入' } }), { times: 1 });
  await page.goto(section('email'));
  const send = page.getByRole('button', { name: '寄一封測試信給我' });
  await send.click();
  await expect(page.getByRole('alert').filter({ hasText: '寄信服務拒絕登入' })).toBeVisible();
  // 伺服器自己出錯時不知道有沒有寄出，不能當成確定的原因。
  await page.route('**/api/admin/test-email', (route) => route.fulfill({ status: 500, json: { error: '伺服器發生錯誤，請稍後再試' } }), { times: 1 });
  await send.click();
  await expect(page.getByRole('alert').filter({ hasText: '伺服器發生錯誤' })).toHaveCount(0);
  await expect(page.getByRole('alert').filter({ hasText: '不確定' })).toBeVisible();

  let saved = { endpoint: 'https://ai.example.com/v1', model: 'old-model', enabled: false, version: 1, hasApiKey: true, canStoreKey: true };
  const sent: Record<string, unknown>[] = [];
  await page.route('**/api/admin/notification-ai', (route) => {
    const method = route.request().method();
    if (method === 'GET') return route.fulfill({ json: saved });
    if (method === 'POST') return route.fulfill({ status: 502, json: { error: 'API 服務拒絕授權，請檢查 Key。' } });
    const body = route.request().postDataJSON();
    sent.push(body);
    if (body.version !== saved.version) return route.fulfill({ status: 409, json: { error: '設定已變更' } });
    saved = { ...saved, endpoint: body.endpoint, model: body.model, enabled: body.enabled, version: saved.version + 1 };
    return route.fulfill({ json: saved });
  });
  await page.goto(section('ai'));
  await page.getByRole('button', { name: '測試連線' }).click();
  await expect(page.getByRole('alert').filter({ hasText: 'API 服務拒絕授權' })).toBeVisible();
  await page.getByLabel('模型名稱').fill('my-model');
  saved = { ...saved, endpoint: 'https://new.example.com/v1', version: 2 };
  await page.getByRole('button', { name: '存好修改' }).click();
  await expect(page.getByRole('alert').filter({ hasText: '剛剛有人先改過了' })).toBeVisible();
  await expect(page.getByLabel('服務網址')).toHaveValue('https://new.example.com/v1');
  await expect(page.getByLabel('模型名稱')).toHaveValue('my-model');
  await page.getByRole('button', { name: '存好修改' }).click();
  await expect.poll(() => sent.at(-1)).toMatchObject({ endpoint: 'https://new.example.com/v1', model: 'my-model', version: 2 });
  await expect(page.getByText('現在存的內容')).toHaveCount(0);
});

test('pages that cannot be reached explain it with the same look as the public pages', async ({ page }, testInfo) => {
  const response = await page.goto('/no-such-page');
  expect(response?.status()).toBe(404);
  await expect(page.getByRole('heading', { name: '找不到這一頁' })).toBeVisible();
  await expect(page.getByRole('link', { name: '回到首頁' })).toBeVisible();
  await assertNoSeriousA11yViolations(page, testInfo, 'not-found');
  await page.goto('/api-credits');
  await expect(page.getByRole('heading', { name: 'API 使用與授權' })).toBeVisible();
  await assertNoSeriousA11yViolations(page, testInfo, 'api-credits');
});
