// tests/e2e/visual.test.ts — 視覺回歸測試（issue #264）
//
// 驗收條件：「視覺回歸測試涵蓋深色／淺色主題」。
// 刻意只對穩定、無第三方腳本／圖表動畫的區塊做截圖比對（登入頁整頁，固定在白天；
// 首頁的主視覺，資料由固定金額的測試交易產生，看的是過去的月份並固定在白天，
// 不受執行當下的日期與時間影響），降低 flaky 的機率。
//
// 基準圖（tests/e2e/visual.test.ts-snapshots/*-linux.png）透過
// `.github/workflows/e2e.yml` 的 "Update visual snapshots"
// （workflow_dispatch）在與正式 CI 相同的 ubuntu runner 上產生、人工檢視
// 後提交，確保與比對環境一致。畫面調整後如何重新產生基準圖，詳見
// tests/e2e/README.md。
import type { Page } from '@playwright/test';
import { test, expect } from './support/fixtures';
import { createE2ETransaction } from './support/testUser';
import { forceTheme, type ThemeMode } from './support/theme';

const THEMES: ThemeMode[] = ['light', 'dark'];

/** 登入前的天空跟著裝置的時間變，把時鐘固定在當地中午才能比對。 */
const atNoon = (page: Page) => page.addInitScript(() => {
  Date.prototype.getHours = () => 12;
  Date.prototype.getMinutes = () => 0;
});

test.describe('visual regression', () => {
  for (const theme of THEMES) {
    // testUser 已建立測試站台的第一位使用者，page 本身保持未登入。
    test(`login page (${theme})`, async ({ page, testUser }) => {
      await atNoon(page);
      await forceTheme(page, theme);
      await page.goto('/login');
      await expect(page.getByRole('heading', { name: 'AssetPilot', exact: true })).toBeVisible();
      await expect(page).toHaveScreenshot(`login-${theme}.png`, {
        maxDiffPixelRatio: 0.02,
      });
    });

    test(`home hero (${theme})`, async ({ authedPage, testUser }) => {
      const date = '2026-10-15';
      await createE2ETransaction(testUser.id, { type: 'income', amount: 50000, date });
      await createE2ETransaction(testUser.id, { type: 'expense', amount: 20000, date });
      await forceTheme(authedPage, theme);
      // 天空跟著現在幾點變，固定在中午才能比對。
      await authedPage.route('**/api/home?*', async route => {
        const response = await route.fetch();
        await route.fulfill({ response, json: { ...await response.json(), hour: 12 } });
      });
      await authedPage.goto(`/dashboard?month=${date.slice(0, 7)}`);

      const hero = authedPage.locator('[data-home="ready"] [data-home-hero]');
      await expect(hero.getByText('30,000').first()).toBeVisible();
      await expect(hero).toHaveScreenshot(`dashboard-hero-${theme}.png`, {
        maxDiffPixelRatio: 0.02,
      });
    });
  }
});
