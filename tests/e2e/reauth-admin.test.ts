// tests/e2e/reauth-admin.test.ts — 超級管理員的危險操作前先確認身分
//
// 還原會取代整個測試資料庫，所以攔下還原的請求，只看它有沒有在確認之後才送出。
import type { Page } from '@playwright/test';
import { query, setAdminRole } from './support/db';
import { test, expect } from './support/fixtures';
import { addAuthenticator, googleOnly, openSecuritySettings, signInAgain } from './support/reauth';
import { ageE2ELogins, countE2EPasskeys, createE2ETestUser, deleteE2ETestUser } from './support/testUser';

const PASSPHRASE = 'correct horse battery staple';

async function chooseBackup(page: Page) {
  await page.locator('input[accept=".apb,.sql"]').setInputFiles({ name: 'old.sql', mimeType: 'application/sql', buffer: Buffer.from('-- AssetPilot') });
}

async function fillPassphrase(page: Page, go: '還原整個網站' | '下載備份') {
  const dialog = page.getByRole('dialog');
  await dialog.getByLabel('備份密語').fill(PASSPHRASE);
  await dialog.getByLabel('再次輸入密語').fill(PASSPHRASE);
  if (go === '還原整個網站') {
    // 沒有輸入「還原」以前不能按。
    await expect(dialog.getByRole('button', { name: go })).toBeDisabled();
    await dialog.getByLabel('輸入「還原」才能繼續').fill('還原');
  }
  await dialog.getByRole('button', { name: go }).click();
}

const userRow = (page: Page, email: string) => page.getByRole('row').filter({ hasText: email });

async function promote(page: Page, email: string) {
  await userRow(page, email).getByRole('button').click();
  await page.getByRole('dialog', { name: email }).getByRole('button', { name: '改成一般管理員' }).click();
  const dialog = page.getByRole('dialog', { name: '調整使用者角色' });
  await expect(dialog).toContainText(email);
  await dialog.getByRole('button', { name: '改成一般管理員' }).click();
}

test('a super admin confirms with a passkey once and the action continues', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  const other = await createE2ETestUser();
  try {
    const { cdp, authenticatorId } = await addAuthenticator(page);
    await openSecuritySettings(page);
    await page.getByRole('button', { name: '新增 Passkey', exact: true }).click();
    await expect.poll(() => countE2EPasskeys(testUser.id)).toBe(1);
    await ageE2ELogins(testUser.id);
    const events: string[] = [];
    cdp.on('WebAuthn.credentialAsserted', () => events.push('confirm'));
    await page.route('**/api/database/import', route => { events.push('upload'); return route.fulfill({ json: {} }); });

    // 有 Passkey 的人不必離開頁面，所以不先提示。沒有通過時檔案不會上傳，填好的密語留著。
    await page.goto('/settings/export');
    await expect(page.getByRole('button', { name: '下載加密備份' })).toBeVisible();
    await cdp.send('WebAuthn.setUserVerified', { authenticatorId, isUserVerified: false });
    await chooseBackup(page);
    await fillPassphrase(page, '還原整個網站');
    const dialog = page.getByRole('dialog');
    await expect(dialog.getByRole('alert')).toContainText('沒有完成確認');
    await expect(dialog.getByLabel('備份密語')).toHaveValue(PASSPHRASE);
    expect(events).toEqual([]);

    await cdp.send('WebAuthn.setUserVerified', { authenticatorId, isUserVerified: true });
    await dialog.getByRole('button', { name: '還原整個網站' }).click();
    await expect(dialog).toHaveCount(0);
    expect(events).toEqual(['confirm', 'upload']);

    // 五分鐘內做別的危險操作不用再確認。
    await page.goto('/settings/admin?tab=users');
    await promote(page, other.email);
    await expect(page.getByRole('dialog')).toHaveCount(0);
    await expect(userRow(page, other.email).getByRole('cell', { name: '一般管理員', exact: true })).toBeVisible();
    expect(events).toEqual(['confirm', 'upload']);

    // 刪除別人用同一個對話框，伺服器的檢查由 Go 測試覆蓋。
    await userRow(page, other.email).getByRole('button').click();
    await page.getByRole('dialog').getByRole('button', { name: '刪除這個使用者' }).click();
    const removal = page.getByRole('dialog', { name: '刪除這個使用者？' });
    await expect(removal).toContainText(other.email);
    await removal.getByLabel('輸入這個人的信箱').fill(other.email);
    await removal.getByRole('button', { name: '刪除使用者' }).click();
    await expect(page.getByRole('dialog')).toHaveCount(0); // 對話框開著時，後面的表格不算看得見
    await expect(userRow(page, other.email)).toHaveCount(0);
    expect(events).toEqual(['confirm', 'upload']);
    expect(await query('SELECT id FROM users WHERE id = $1', [other.id])).toEqual([]);
  } finally {
    await deleteE2ETestUser(other.id);
  }
});

test('a super admin with only Google is told before choosing a file and comes back to the same page', async ({ authedPage: page, testUser, baseURL }) => {
  await setAdminRole(testUser.id, 'super');
  await googleOnly(page, testUser.id);
  await page.goto('/settings/export');
  await expect(page.getByText('要先重新登入', { exact: false })).toBeVisible();
  await page.getByRole('button', { name: '下載加密備份' }).click();
  await expect(page.getByText('請重新登入，五分鐘內再操作一次', { exact: false })).toBeVisible();
  await chooseBackup(page);
  await expect(page.getByRole('dialog')).toHaveCount(0);
  await signInAgain(page, baseURL, '/settings/export');

  await expect(page.getByRole('button', { name: '下載加密備份' })).toBeVisible();
  await expect(page.getByRole('button', { name: '重新登入' })).toHaveCount(0);
  await page.getByRole('button', { name: '下載加密備份' }).click();
  const download = page.waitForEvent('download');
  await fillPassphrase(page, '下載備份');
  expect((await download).suggestedFilename()).toMatch(/\.apb$/);
});

test('changing the cloud backup location explains before the form is filled in', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  await googleOnly(page, testUser.id);
  let sent = 0;
  await page.route('**/api/database/mega-s4', route => {
    if (route.request().method() === 'PUT') sent += 1;
    return route.fulfill({ json: { configured: true, bucket: 'backup', prefix: 'daily', region: 'eu-central-1', endpoint: 'https://s3.example', missing: [] } });
  });
  await page.goto('/settings/export');
  await page.getByRole('button', { name: '設定', exact: true }).click();
  await expect(page.getByText('請重新登入，五分鐘內再操作一次', { exact: false })).toBeVisible();
  // 只改前綴不用確認。
  await page.getByLabel('Prefix').fill('weekly');
  await page.getByRole('button', { name: '儲存設定' }).click();
  await expect.poll(() => sent).toBe(1);

  await page.getByRole('button', { name: '設定', exact: true }).click();
  await page.getByLabel('Bucket 名稱').fill('elsewhere');
  await page.getByRole('button', { name: '儲存設定' }).click();
  await expect(page.getByText('請重新登入，五分鐘內再操作一次', { exact: false })).toBeVisible();
  expect(sent).toBe(1);
});

test('promoting someone with only Google returns to the user list after signing in again', async ({ authedPage: page, testUser, baseURL }) => {
  await setAdminRole(testUser.id, 'super');
  const other = await createE2ETestUser();
  try {
    await googleOnly(page, testUser.id);
    await page.goto('/settings/admin?tab=users');
    await promote(page, other.email);
    await expect(page.getByRole('dialog').getByText('請重新登入，五分鐘內再操作一次', { exact: false })).toBeVisible();
    await signInAgain(page, baseURL, '/settings/admin?tab=users');
    await promote(page, other.email);
    await expect(userRow(page, other.email).getByRole('cell', { name: '一般管理員', exact: true })).toBeVisible();
  } finally {
    await deleteE2ETestUser(other.id);
  }
});

test('a read-only admin cannot open the cloud backup settings they are not allowed to save', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'readonly');
  await page.goto('/settings/export');
  await expect(page.getByText('Prefix：')).toBeVisible();
  await expect(page.getByRole('button', { name: '設定', exact: true })).toBeDisabled();
  await expect(page.getByRole('button', { name: '重新登入' })).toHaveCount(0);
});

test('the restore dialog starts on cancel and still shows what will be overwritten on a small phone', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  await page.setViewportSize({ width: 360, height: 560 });
  await page.goto('/settings/export');
  await expect(page.getByRole('button', { name: '下載加密備份' })).toBeVisible();
  await chooseBackup(page);
  const dialog = page.getByRole('dialog', { name: '用備份蓋掉整個網站？' });
  await expect(dialog.getByRole('button', { name: '取消' })).toBeFocused();
  await expect(dialog.getByText('所有使用者現在的帳、帳戶、設定都會換成備份當時的內容', { exact: false })).toBeInViewport();
});
