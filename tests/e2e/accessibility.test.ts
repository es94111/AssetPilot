// tests/e2e/accessibility.test.ts — 無障礙檢測（issue #264）
//
// 驗收條件：「無障礙檢測（axe）納入 CI，重大違規視為失敗」「涵蓋深色／淺色主題」。
// 對主要頁面（含未登入的 /login）各以淺色、深色主題跑一次 axe 掃描；
// critical／serious 違規會讓測試失敗，其餘等級只記錄於報表附件
// （見 tests/e2e/support/a11y.ts）。
import type { Locator } from '@playwright/test';
import { test, expect } from './support/fixtures';
import { query, setAdminRole } from './support/db';
import { createE2ETransaction } from './support/testUser';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { forceTheme, type ThemeMode } from './support/theme';

const THEMES: ThemeMode[] = ['light', 'dark'];

test.describe('accessibility — public pages', () => {
  for (const theme of THEMES) {
    test(`login page has no serious violations (${theme})`, async ({ page, testUser }, testInfo) => {
      await forceTheme(page, theme);
      await page.goto('/login');
      await expect(page.getByRole('heading', { name: 'AssetPilot', exact: true })).toBeVisible();
      await expect(page.locator('[aria-busy="true"]')).toHaveCount(0);
      await assertNoSeriousA11yViolations(page, testInfo, `login-${theme}`);
      await page.getByText('登不進去？', { exact: true }).click();
      await expect(page.getByRole('link', { name: '用復原碼救回帳號' })).toBeVisible();
      await assertNoSeriousA11yViolations(page, testInfo, `login-help-${theme}`);
    });

    for (const [path, heading] of [
      ['/', '這個月還能花多少， 打開就知道。'], ['/login/recovery', '輸入復原碼'], ['/setup', '這個網站已經設定好了'],
      ['/privacy', '隱私權政策'], ['/terms', '服務條款'], ['/account-deletion', '刪除 AssetPilot 帳號'],
      ['/mcp', 'AssetPilot MCP / OAuth'], ['/offline', '目前離線'],
    ]) {
      test(`${path} has no serious violations (${theme})`, async ({ page, testUser }, testInfo) => {
        await forceTheme(page, theme);
        await page.goto(path);
        await expect(page.getByRole('heading', { name: heading, level: 1 })).toBeVisible();
        await assertNoSeriousA11yViolations(page, testInfo, `${path}-${theme}`);
      });
    }
  }
});

// 字級 200% 與 360 寬：內容可以往下捲，不能往旁邊超出或被切掉。
for (const path of ['/', '/login', '/login/recovery', '/privacy', '/account-deletion', '/offline']) {
  test(`${path} fits a narrow phone with text at 200%`, async ({ page, testUser }) => {
    await page.setViewportSize({ width: 360, height: 740 });
    await page.addInitScript(() => document.addEventListener('DOMContentLoaded', () => { document.documentElement.style.fontSize = '200%'; }));
    await page.goto(path);
    await expect(page.getByRole('heading', { level: 1 })).toBeVisible();
    expect(await page.locator('html').evaluate(el => el.scrollWidth - el.clientWidth)).toBeLessThanOrEqual(0);
  });
}

test.describe('accessibility — authenticated pages', () => {
  const PAGES: Array<{ path: string; label: string; heading: string }> = [
    { path: '/dashboard', label: 'dashboard', heading: '首頁' },
    { path: '/finance/transactions', label: 'transactions', heading: '交易' },
    { path: '/finance/budget', label: 'budget', heading: '規劃' },
    { path: '/finance/info-board', label: 'info-board', heading: '分析' },
    { path: '/stocks/portfolio', label: 'portfolio', heading: '投資' },
    { path: '/finance/reports', label: 'reports', heading: '分析' },
  ];

  for (const theme of THEMES) {
    for (const { path, label, heading } of PAGES) {
      test(`${label} has no serious violations (${theme})`, async ({ authedPage, testUser }, testInfo) => {
        await createE2ETransaction(testUser.id, { type: 'expense', amount: 1000 });
        await forceTheme(authedPage, theme);
        await authedPage.goto(path);
        // 等待頁面主要內容（標題）渲染完成，避免掃到載入骨架畫面。
        // AppLayout 可能補一個與可見標題文字相同的 sr-only <h1>，取第一個即可。
        await expect(authedPage.getByRole('heading', { name: heading }).first()).toBeVisible();
        await expect(authedPage.locator('#main-content [aria-busy="true"]')).toHaveCount(0);
        await assertNoSeriousA11yViolations(authedPage, testInfo, `${label}-${theme}`);
      });
    }
  }
});

test('transaction dialogs keep an operable close control and restore keyboard focus', async ({ authedPage, testUser }, testInfo) => {
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 1260, note: '合成資料 家庭採買' });
  await authedPage.setViewportSize({ width: 390, height: 844 });
  await authedPage.goto('/finance/transactions');

  const create = authedPage.getByRole('button', { name: '記一筆', exact: true }).filter({ visible: true });
  await expect(create).toBeEnabled();
  await create.focus();
  await create.press('Enter');
  await expect(authedPage.getByRole('dialog', { name: '記一筆' })).toBeVisible();
  await authedPage.keyboard.press('Escape');
  await expect(authedPage.getByRole('dialog')).toBeHidden();
  await expect(create).toBeFocused();

  const row = authedPage.getByRole('listitem').filter({ hasText: '合成資料 家庭採買' }).getByRole('button');
  await row.focus();
  await row.press('Enter');
  const detail = authedPage.getByRole('dialog', { name: '交易明細' });
  await expect(detail).toBeVisible();
  await assertNoSeriousA11yViolations(authedPage, testInfo, 'transaction-detail');
  await detail.getByRole('button', { name: '刪除這筆' }).click();
  const confirmation = authedPage.getByRole('dialog', { name: '刪除這筆交易？' });
  await expect(confirmation).toBeVisible();
  await expect(confirmation).toHaveAccessibleDescription(/.+/);
  await expect(confirmation).toContainText('合成資料 家庭採買');
  await expect(confirmation).toContainText('−1,260');
  await assertNoSeriousA11yViolations(authedPage, testInfo, 'transaction-delete-confirmation');
  await confirmation.getByRole('button', { name: '關閉', exact: true }).click();
  await expect(confirmation).toBeHidden();
  await expect(detail.getByText('合成資料 家庭採買')).toBeVisible();

  const edit = detail.getByRole('button', { name: '編輯這筆' });
  await edit.focus();
  await edit.press('Enter');
  const form = authedPage.getByRole('dialog', { name: '編輯交易' });
  await form.getByRole('button', { name: '存好修改', exact: true }).click();
  await expect(form).toBeHidden();
  await expect(edit).toBeFocused();
  await authedPage.keyboard.press('Escape');
  await expect(detail).toBeHidden();
  await expect(row).toBeFocused();
});

test('a narrow information board scrolls with the keyboard', async ({ authedPage, testUser }) => {
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 1000 });
  await authedPage.setViewportSize({ width: 390, height: 844 });
  await authedPage.goto('/finance/info-board');
  const region = authedPage.getByRole('region', { name: /每月收支$/ });
  await expect(region).toBeVisible();
  // 手機一打開就看得到最近一個月的數字，項目名稱固定在左邊。
  await region.scrollIntoViewIfNeeded();
  await expect(region.locator('thead [data-now]')).toBeInViewport();
  await expect(region.getByRole('columnheader', { name: '項目' })).toBeInViewport();
  await region.focus();
  await region.press('Home'); // 先動一下，之後就不會自己對準最近的月份
  await region.evaluate(node => { node.scrollLeft = 0; });
  await expect(region).toBeFocused();
  await region.press('ArrowRight');
  await expect.poll(() => region.evaluate(node => node.scrollLeft)).toBeGreaterThan(0);
});

// 後台的三張寬表格都要有內容才量得出能不能捲動。
async function seedAdminRecords(userId: string, email: string) {
  await query(`INSERT INTO report_schedules (id, user_id, freq, hour, last_run, last_summary) VALUES ($1, $1, 'monthly', 9, $2, '手動：Email 寄送成功（smtp），內容包含上個月的收入、支出與投資摘要')`, [userId, Date.now()]);
  await query(`INSERT INTO login_attempt_logs (id, user_id, email, login_at, ip_address, login_method, is_success, failure_reason, country, user_agent) VALUES ($1, $1, $2, $3, '198.51.100.200', 'passkey', 0, 'credential_not_found', 'TW', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/143.0 Safari/537.36')`, [userId, email, Date.now()]);
  await query(`INSERT INTO data_operation_audit_log (id, user_id, role, action, ip_address, "timestamp", result, metadata) VALUES ($1, $1, 'super', 'admin.user.role_change', '198.51.100.200', $2, 'success', '{"target_email":"someone.with.a.long.address@example.com","old_role":"user","new_role":"readonly"}')`, [userId, new Date().toISOString()]);
  return async () => { for (const table of ['report_schedules', 'login_attempt_logs', 'data_operation_audit_log']) await query(`DELETE FROM ${table} WHERE user_id = $1`, [userId]); };
}
const ADMIN_TABLES = [
  ['報表寄送', '寄送排程'],
  ['登入紀錄', '所有人的登入紀錄'],
  ['操作紀錄', '操作紀錄清單'],
] as const;

test('narrow admin tabs expose named tables that scroll with the keyboard', async ({ authedPage, testUser }, testInfo) => {
  // 三區各跑一次 axe 掃描、逐一 Tab 導覽並等鍵盤捲動動畫靜止，
  // 在 CI 負載下可能超過預設 30 秒；放寬的是時間預算，不是驗收條件。
  test.setTimeout(60_000);
  await setAdminRole(testUser.id, 'readonly');
  const clean = await seedAdminRecords(testUser.id, testUser.email);
  await forceTheme(authedPage, 'light');
  // 手機改成一筆兩行的清單（下一項測試），表格最窄出現在 600。
  await authedPage.setViewportSize({ width: 600, height: 900 });

  async function tabUntilFocused(target: Locator) {
    for (let step = 0; step < 70; step++) {
      if (await target.evaluate(element => element === document.activeElement)) return;
      await authedPage.keyboard.press('Tab');
    }
    await expect(target).toBeFocused();
  }

  for (const [tab, label] of ADMIN_TABLES) {
    await authedPage.goto('/settings/admin');
    await expect(authedPage.getByRole('heading', { name: /要注意|都正常/ })).toBeVisible();
    await tabUntilFocused(authedPage.getByRole('list').getByRole('link', { name: new RegExp(`^${tab}`) }));
    await authedPage.keyboard.press('Enter');
    await expect(authedPage.getByRole('heading', { name: tab, exact: true })).toBeVisible();
    await expect(authedPage.getByRole('table')).toBeVisible();
    const tabbableRegions = await authedPage.locator('[data-slot="table-container"][tabindex="0"]').evaluateAll(
      tables => tables.map(table => table.getAttribute('aria-label')),
    );
    expect(tabbableRegions).toContain(label);
    await assertNoSeriousA11yViolations(authedPage, testInfo, label);

    const region = authedPage.getByRole('region', { name: label, exact: true });
    await tabUntilFocused(region);
    const headings = region.getByRole('columnheader');
    await expect(headings.first()).toBeInViewport({ ratio: 0.95 });
    const lastOffset = await region.evaluate(node => node.scrollWidth - node.clientWidth);
    const scrollOffset = () => region.evaluate(node => node.scrollLeft);
    // Chromium 的鍵盤捲動是動畫式的（每按一次約 40px、歷時約 150ms）：
    // 在前一次動畫尚未結束（尤其尾端）就再按 ArrowRight，該次按鍵會被
    // 併入／吞掉而幾乎不產生位移（本機量測曾只前進 2–8px，CI 負載下
    // 曾完全卡在 40px）。因此每次按鍵前先等捲動靜止；若按鍵仍被吞，
    // 靜止後重按——如同真實使用者再按一次。要求不變：必須只靠鍵盤
    // 捲到最右且最後一個欄位標題完整可見，捲不動仍會在下方斷言失敗。
    async function waitForScrollSettled() {
      let previous = await scrollOffset();
      let stableSamples = 0;
      for (let sample = 0; sample < 100 && stableSamples < 2; sample++) {
        await authedPage.waitForTimeout(50);
        const current = await scrollOffset();
        stableSamples = current === previous ? stableSamples + 1 : 0;
        previous = current;
      }
    }
    for (let step = 0; step < 20; step++) {
      const currentOffset = await scrollOffset();
      if (currentOffset >= lastOffset - 1) break;
      let advanced = false;
      for (let attempt = 0; attempt < 3 && !advanced; attempt++) {
        await authedPage.keyboard.press('ArrowRight');
        advanced = await expect
          .poll(scrollOffset, { timeout: 3_000 })
          .toBeGreaterThan(currentOffset)
          .then(() => true, () => false);
        // 不論成功或被吞，都等動畫靜止後才讀取位置／再按下一鍵。
        await waitForScrollSettled();
      }
      expect(advanced, `ArrowRight 應讓「${label}」向右捲動`).toBe(true);
    }
    expect(await scrollOffset()).toBeGreaterThanOrEqual(lastOffset - 1);
    await expect(headings.last()).toBeInViewport({ ratio: 0.95 });
  }
  await clean();
});

test('phones list admin records without sideways scrolling and open the details with the keyboard', async ({ authedPage, testUser }, testInfo) => {
  test.setTimeout(60_000);
  await setAdminRole(testUser.id, 'readonly');
  const clean = await seedAdminRecords(testUser.id, testUser.email);
  await authedPage.setViewportSize({ width: 390, height: 844 });
  for (const [tab, label] of ADMIN_TABLES) {
    await authedPage.goto('/settings/admin');
    await authedPage.getByRole('list').getByRole('link', { name: new RegExp(`^${tab}`) }).click();
    const list = authedPage.getByRole('list', { name: label, exact: true });
    const row = list.getByRole('button').first();
    await expect(row).toBeVisible();
    expect(await authedPage.locator('html').evaluate(el => el.scrollWidth - el.clientWidth)).toBeLessThanOrEqual(0);
    await assertNoSeriousA11yViolations(authedPage, testInfo, `${label}-phone`);
    await row.focus();
    await authedPage.keyboard.press('Enter');
    await expect(authedPage.getByRole('dialog')).toBeVisible();
    await authedPage.keyboard.press('Escape');
    await expect(authedPage.getByRole('dialog')).toBeHidden();
    await expect(row).toBeFocused();
  }
  await clean();
});

test('the browser frame follows the saved app theme', async ({ page, testUser }) => {
  await page.emulateMedia({ colorScheme: 'dark' });
  await page.addInitScript(() => localStorage.setItem('theme', 'light'));
  await page.goto('/login');
  await expect(page.locator('html')).toHaveCSS('color-scheme', 'light');
  const chrome = page.locator('meta[name="theme-color"]');
  await expect(chrome).toHaveCount(1);
  await expect(chrome).toHaveAttribute('content', '#dcecf8');
});
