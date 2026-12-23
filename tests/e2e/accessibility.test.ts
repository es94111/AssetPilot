// tests/e2e/accessibility.test.ts — 無障礙檢測（issue #264）
//
// 驗收條件：「無障礙檢測（axe）納入 CI，重大違規視為失敗」「涵蓋深色／淺色主題」。
// 對主要頁面（含未登入的 /login）各以淺色、深色主題跑一次 axe 掃描；
// critical／serious 違規會讓測試失敗，其餘等級只記錄於報表附件
// （見 tests/e2e/support/a11y.ts）。
import type { Locator } from '@playwright/test';
import { getDB } from '../../lib/db';
import { test, expect } from './support/fixtures';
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
    });
  }
});

test.describe('accessibility — authenticated pages', () => {
  const PAGES: Array<{ path: string; label: string; heading: string }> = [
    { path: '/dashboard', label: 'dashboard', heading: '儀表板' },
    { path: '/finance/transactions', label: 'transactions', heading: '交易記錄' },
    { path: '/finance/budget', label: 'budget', heading: '預算管理' },
    { path: '/finance/info-board', label: 'info-board', heading: '滿月資訊版' },
    { path: '/stocks/portfolio', label: 'portfolio', heading: '持股總覽' },
    { path: '/finance/reports', label: 'reports', heading: '統計報表' },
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

  const create = authedPage.getByRole('button', { name: '記一筆', exact: true });
  await expect(create).toBeEnabled();
  await create.focus();
  await create.press('Enter');
  await expect(authedPage.getByRole('dialog', { name: '記一筆' })).toBeVisible();
  await authedPage.keyboard.press('Escape');
  await expect(authedPage.getByRole('dialog')).toBeHidden();
  await expect(create).toBeFocused();

  await authedPage.getByRole('button', { name: /^刪除/ }).first().click();
  const confirmation = authedPage.getByRole('dialog', { name: '確認刪除' });
  await expect(confirmation).toBeVisible();
  await expect(confirmation).toHaveAccessibleDescription(/.+/);
  await assertNoSeriousA11yViolations(authedPage, testInfo, 'transaction-delete-confirmation');
  await confirmation.getByRole('button', { name: '關閉', exact: true }).click();
  await expect(confirmation).toBeHidden();
  await expect(authedPage.getByText('合成資料 家庭採買').filter({ visible: true })).toBeVisible();

  const edit = authedPage.getByRole('button', { name: /^編輯/ }).first();
  await edit.focus();
  await edit.press('Enter');
  const form = authedPage.getByRole('dialog');
  await form.getByRole('button', { name: '儲存', exact: true }).click();
  await expect(form).toBeHidden();
  await expect(authedPage.getByRole('heading', { name: '交易記錄', level: 2 })).toBeFocused();
});

test('a narrow information board scrolls with the keyboard', async ({ authedPage }) => {
  await authedPage.setViewportSize({ width: 390, height: 844 });
  await authedPage.goto('/finance/info-board');
  const region = authedPage.getByRole('region', { name: '滿月資訊版年度月表' });
  await expect(region).toBeVisible();
  await region.focus();
  await expect(region).toBeFocused();
  await region.press('ArrowRight');
  await expect.poll(() => region.evaluate(node => node.scrollLeft)).toBeGreaterThan(0);
});

test('narrow admin tabs expose named tables that scroll with the keyboard', async ({ authedPage, testUser }, testInfo) => {
  // 三個 tab 各跑一次 axe 掃描、逐一 Tab 導覽並等鍵盤捲動動畫靜止，
  // 在 CI 負載下可能超過預設 30 秒；放寬的是時間預算，不是驗收條件。
  test.setTimeout(60_000);
  getDB().run("UPDATE users SET is_admin = 1, admin_role = 'readonly' WHERE id = ?", [testUser.id]);
  await forceTheme(authedPage, 'light');
  await authedPage.setViewportSize({ width: 390, height: 844 });
  await authedPage.goto('/settings/admin');

  async function tabUntilFocused(target: Locator) {
    for (let step = 0; step < 70; step++) {
      if (await target.evaluate(element => element === document.activeElement)) return;
      await authedPage.keyboard.press('Tab');
    }
    await expect(target).toBeFocused();
  }

  for (const [tab, label] of [
    ['報表排程', '排程列表'],
    ['登入稽核', '全部使用者登入紀錄'],
    ['資料稽核', '資料稽核紀錄'],
  ]) {
    await tabUntilFocused(authedPage.getByRole('button', { name: tab, exact: true }));
    await authedPage.keyboard.press('Enter');
    await expect(authedPage.getByRole('heading', { name: label, exact: true })).toBeVisible();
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
});

test('the browser frame follows the saved app theme', async ({ page, testUser }) => {
  await page.emulateMedia({ colorScheme: 'dark' });
  await page.addInitScript(() => localStorage.setItem('theme', 'light'));
  await page.goto('/login');
  await expect(page.locator('html')).toHaveCSS('color-scheme', 'light');
  const chrome = page.locator('meta[name="theme-color"]');
  await expect(chrome).toHaveCount(1);
  await expect(chrome).toHaveAttribute('content', '#b83d5d');
});
