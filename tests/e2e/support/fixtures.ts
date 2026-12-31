// tests/e2e/support/fixtures.ts — 共用 Playwright fixtures
//
// 提供已登入（authedPage）與未登入（page）兩種情境。
// 每個測試會各自建立一個全新的 E2E 測試使用者，測試結束後自動清除，
// 彼此獨立、可並行執行，且不依賴任何正式環境 OAuth 憑證（見 testUser.ts）。
import { randomBytes } from 'node:crypto';
import { test as base, expect, type Page } from '@playwright/test';
import { query } from './db';
import { createE2ETestUser, deleteE2ETestUser, type E2ETestUser } from './testUser';

type Fixtures = {
  testUser: E2ETestUser;
  authedPage: Page;
};

export const test = base.extend<Fixtures>({
  // 全域限流是每個 IP 15 分鐘 600 次。整套測試共用一個來源會撞到上限，後面的測試全部收到 429，
  // 所以每個測試各用一個保留給測試的位址（198.18.0.0/15），等同不同訪客。
  extraHTTPHeaders: async ({ extraHTTPHeaders }, use) => {
    const [a, b, c] = randomBytes(3);
    await use({ ...extraHTTPHeaders, 'X-Forwarded-For': `198.${18 + (a % 2)}.${b}.${c}` });
  },

  testUser: async ({}, use) => {
    const user = await createE2ETestUser();
    await use(user);
    // testkit 不清報表排程，留下來會出現在別的測試的後台。
    await query('DELETE FROM report_schedules WHERE user_id = $1', [user.id]);
    await deleteE2ETestUser(user.id);
  },

  authedPage: async ({ page, baseURL, testUser }, use) => {
    await page.context().addCookies([
      {
        name: 'authToken',
        value: testUser.token,
        url: baseURL,
      },
    ]);
    await use(page);
  },
});

export { expect };
