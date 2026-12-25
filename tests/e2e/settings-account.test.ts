// tests/e2e/settings-account.test.ts — 帳號與安全：現在安不安全、刪除前說清楚、確認身分過期
import type { Page } from '@playwright/test';
import { test, expect } from './support/fixtures';
import { addAuthenticator, openSecuritySettings } from './support/reauth';
import { ageE2ELogins, countE2EPasskeys, createE2ELogin } from './support/testUser';

const add = (page: Page) => page.getByRole('button', { name: '新增 Passkey', exact: true });
const safety = (page: Page) => page.locator('[data-safety]');

test.beforeEach(async ({ authedPage: page }) => {
  // 瀏覽器內建的視窗一次都不能出現。離開頁面的提醒除外。
  page.on('dialog', (dialog) => { if (dialog.type() !== 'beforeunload') throw new Error(`瀏覽器視窗：${dialog.message()}`); });
});

test('摘要跟著登入方式和復原碼改變，按鈕直接完成缺的那一樣', async ({ authedPage: page, testUser }) => {
  await addAuthenticator(page);
  await openSecuritySettings(page);
  await expect(safety(page)).toHaveAttribute('data-safety', 'none');
  await expect(page.getByText('登出後會進不來', { exact: true })).toBeVisible();
  await page.getByRole('button', { name: '現在新增 Passkey' }).click();
  await expect.poll(() => countE2EPasskeys(testUser.id)).toBe(1);
  await expect(safety(page)).toHaveAttribute('data-safety', 'risk');

  await page.getByRole('button', { name: '現在產生復原碼' }).click();
  const dialog = page.getByRole('dialog');
  await expect(dialog.getByRole('listitem')).toHaveCount(10);
  // 還沒存就要關掉時先問一次，再按一次才關。
  await page.keyboard.press('Escape');
  await expect(dialog.getByRole('alert')).toContainText('關掉後就看不到了');
  await dialog.getByRole('button', { name: '抄好了，關掉' }).click();
  await expect(dialog).toHaveCount(0);
  await expect(safety(page)).toHaveAttribute('data-safety', 'single');
  await expect(page.getByText('還有 10 組可以用')).toBeVisible();

  // 已經有一批時，先說舊的會失效，預設停在「先不要」。
  await page.getByRole('button', { name: '換一批新的' }).click();
  await expect(page.getByRole('dialog')).toContainText('現在這 10 組會馬上失效');
  await expect(page.getByRole('dialog').getByRole('button', { name: '先不要' })).toBeFocused();
});

test('唯一的登入方式不能刪，有兩種時改名和刪除都要自己確定', async ({ authedPage: page, testUser }) => {
  const { cdp } = await addAuthenticator(page);
  await openSecuritySettings(page);
  await add(page).click();
  await expect.poll(() => countE2EPasskeys(testUser.id)).toBe(1);
  const group = page.getByRole('region', { name: '登入方式' });
  const first = group.locator('li button').filter({ hasText: '建立' });
  await first.click();
  await page.getByRole('dialog').getByRole('button', { name: '刪除' }).click();
  await expect(page.getByRole('dialog').last()).toContainText('這是你唯一的登入方式');
  await page.getByRole('dialog').last().getByRole('button', { name: '關閉' }).last().click();
  expect(await countE2EPasskeys(testUser.id)).toBe(1);

  // 第二台裝置：另一個驗證器。
  await cdp.send('WebAuthn.disable');
  await addAuthenticator(page);
  await add(page).click();
  await expect.poll(() => countE2EPasskeys(testUser.id)).toBe(2);
  await expect(first).toHaveCount(2);
  await first.last().click();
  await page.getByRole('dialog').getByLabel('名稱').fill('舊手機');
  await page.getByRole('dialog').getByRole('button', { name: '存好名稱' }).click();
  await group.getByRole('button', { name: /^舊手機/ }).click();
  await page.getByRole('dialog').getByRole('button', { name: '刪除' }).click();
  const ask = page.getByRole('dialog').filter({ hasText: '刪除「舊手機」？' });
  await expect(ask.getByRole('button', { name: '先不要' })).toBeFocused();
  await ask.getByRole('button', { name: '刪除', exact: true }).click();
  await expect.poll(() => countE2EPasskeys(testUser.id)).toBe(1);
  await expect(group.getByText('舊手機')).toHaveCount(0);
});

test('確認過身分但放了超過五分鐘，畫面自己請人再確認一次', async ({ authedPage: page, testUser }) => {
  await addAuthenticator(page);
  await openSecuritySettings(page);
  await add(page).click();
  await expect.poll(() => countE2EPasskeys(testUser.id)).toBe(1);
  await ageE2ELogins(testUser.id);
  await page.clock.install();
  await openSecuritySettings(page);
  await add(page).click();
  await expect(page.getByText('已確認是你本人', { exact: false })).toBeVisible();
  await page.clock.fastForward('05:01');
  await expect(page.getByText('剛才的確認超過五分鐘了')).toBeVisible();
  await page.getByRole('button', { name: '用 Passkey 確認' }).click();
  await expect(page.getByRole('button', { name: '建立新的 Passkey' })).toBeVisible();
});

test('登出別台裝置前先說會怎樣，沒有網路時不假裝成功', async ({ authedPage: page, testUser }) => {
  await createE2ELogin(testUser.id);
  await openSecuritySettings(page);
  const group = page.getByRole('region', { name: '登入中的裝置' });
  const end = group.getByRole('button', { name: /^登出 / });
  await expect(end).toHaveCount(1);
  await end.click();
  const dialog = page.getByRole('dialog');
  await expect(dialog).toContainText('還沒上傳的帳');
  await page.context().setOffline(true);
  await dialog.getByRole('button', { name: '登出', exact: true }).click();
  await expect(dialog.getByRole('alert')).toContainText('沒有網路');
  await page.context().setOffline(false);
  await dialog.getByRole('button', { name: '登出', exact: true }).click();
  await expect(dialog).toHaveCount(0);
  await expect(end).toHaveCount(0);
});

test('刪除帳號先說會少掉什麼，信箱不對不會送出', async ({ authedPage: page }) => {
  let sent = 0;
  await page.route('**/api/account/settings/delete', (route) => { sent += 1; return route.abort(); });
  await openSecuritySettings(page);
  await page.getByRole('button', { name: '刪除我的帳號' }).click();
  const dialog = page.getByRole('dialog');
  await expect(dialog).toContainText('個人帳本的交易、帳戶、投資、發票與照片全部刪除');
  await expect(dialog.getByRole('link', { name: '先下載備份' })).toHaveAttribute('href', '/settings/export');
  await dialog.getByRole('textbox').fill('someone@else.test');
  await dialog.getByRole('button', { name: '永久刪除帳號' }).click();
  await expect(dialog.getByText('和你的信箱不一樣')).toBeVisible();
  expect(sent).toBe(0);
});

test('名稱、時區和幣別改完看得到新的樣子', async ({ authedPage: page }) => {
  await openSecuritySettings(page);
  for (const [row, fill, value] of [
    ['顯示名稱', (dialog: ReturnType<Page['getByRole']>) => dialog.getByLabel('顯示名稱').fill('阿明'), '阿明'],
    ['時區', (dialog: ReturnType<Page['getByRole']>) => dialog.getByLabel('時區').selectOption('Asia/Tokyo'), '日本'],
    ['預設幣別', (dialog: ReturnType<Page['getByRole']>) => dialog.getByLabel('預設幣別').selectOption('JPY'), '日圓 JPY'],
  ] as const) {
    await page.getByRole('button', { name: new RegExp(`^${row}`) }).click();
    const dialog = page.getByRole('dialog');
    await fill(dialog);
    await dialog.getByRole('button', { name: '存好' }).click();
    await expect(dialog).toHaveCount(0);
    await expect(page.getByRole('button', { name: new RegExp(`^${row}`) })).toContainText(value);
  }
});
