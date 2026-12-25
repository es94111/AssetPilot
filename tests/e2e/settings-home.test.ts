// tests/e2e/settings-home.test.ts — 設定的首頁：每一項現在是什麼，外觀按了馬上生效
import { test, expect } from './support/fixtures';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { forceTheme } from './support/theme';

const home = '[data-settings="home"]';

test('打開設定先看到首頁，每一列寫著現在的狀態，也進得去', async ({ authedPage: page }) => {
  await page.goto('/settings');
  await expect(page).toHaveURL(/\/settings$/);
  const list = page.locator(home);
  // 新帳號沒有登入方式，也沒有復原碼。
  await expect(list.getByRole('link', { name: /^帳號與安全/ })).toContainText('需要處理');
  await expect(list.getByRole('link', { name: /^帳本與成員/ })).toContainText('個人帳本');
  await expect(list.getByRole('link', { name: /^管理後台/ })).toHaveCount(0);
  for (const [name, path] of [[/^帳號與安全/, '/settings/account'], [/^通知/, '/settings/notifications'], [/^帳本與成員/, '/settings/ledgers'], [/^分類/, '/finance/categories'], [/^匯入匯出/, '/settings/export']] as const) {
    await expect(list.getByRole('link', { name })).toHaveAttribute('href', path);
  }
  await list.getByRole('link', { name: /^通知/ }).click();
  await expect(page).toHaveURL(/\/settings\/notifications$/);
  // 從任何一頁都回得到首頁。
  await page.locator('main').getByRole('link', { name: '總覽', exact: true }).click();
  await expect(page.locator(home)).toBeVisible();
});

test('外觀和漲跌顏色按了馬上換，重新整理後還在', async ({ authedPage: page }) => {
  await page.goto('/settings');
  const root = page.locator('html');
  await page.getByRole('radio', { name: '深色' }).check({ force: true });
  await expect(root).toHaveClass(/dark-mode/);
  await page.getByRole('radio', { name: '綠漲紅跌' }).check({ force: true });
  await expect(root).toHaveAttribute('data-gain', 'green');
  await page.reload();
  await expect(root).toHaveClass(/dark-mode/);
  await expect(root).toHaveAttribute('data-gain', 'green');
  await expect(page.getByRole('radio', { name: '深色' })).toBeChecked();
  await expect(page.getByRole('radio', { name: '綠漲紅跌' })).toBeChecked();
});

test('讀不到狀態時照樣能進去，不亂寫', async ({ authedPage: page }) => {
  await page.route(/\/api\/account\/(passkeys|recovery-codes)$/, (route) => route.fulfill({ status: 500, json: { error: 'x' } }));
  await page.goto('/settings');
  const row = page.locator(home).getByRole('link', { name: /^帳號與安全/ });
  await expect(page.locator(home).getByRole('link', { name: /^帳本與成員/ })).toContainText('個人帳本');
  await expect(row).not.toContainText(/安全$|需要處理/);
  await expect(row).toHaveAttribute('href', '/settings/account');
});

for (const theme of ['light', 'dark'] as const) {
  test(`settings home has no serious accessibility violations (${theme})`, async ({ authedPage: page }, testInfo) => {
    await forceTheme(page, theme);
    await page.goto('/settings');
    await expect(page.locator(home).getByRole('link', { name: /^帳號與安全/ })).toContainText('需要處理');
    await assertNoSeriousA11yViolations(page, testInfo, `settings-home-${theme}`);
  });
}
