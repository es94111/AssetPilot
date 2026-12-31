// playwright.config.ts — E2E / 視覺回歸 / 無障礙測試設定（issue #264）
//
// - 被測的是正式環境的組合：Go 伺服器送出 web-dist 的靜態網頁，過程中沒有 Node 伺服器。
// - 測試資料全部由 tests/e2e/support 建立，不依賴 Google 等正式環境 OAuth 憑證。
// - 伺服器以 NODE_ENV=production 執行，authToken cookie 因而帶 `Secure` 旗標；
//   Chromium 將 http://localhost 視為 potentially trustworthy origin，仍會正常設置／送出，
//   故可照常以 context.addCookies() 注入已登入 session。
// - 只接受名稱以 _test 或 _e2e 結尾的資料庫，避免測試資料寫進平常使用的資料庫。
import { defineConfig, devices } from '@playwright/test';

process.env.DATABASE_URL ||= 'postgres://assetpilot:assetpilot@localhost:5432/assetpilot_e2e';
process.env.JWT_SECRET ||= 'e2e-test-jwt-secret-do-not-use-in-production-0123456789';
process.env.API_TOKEN_ENCRYPTION_KEY ||= Buffer.alloc(32).toString('hex');

// 指定 E2E_BASE_URL 時測試已經在執行的伺服器（例如容器映像），不建置也不啟動。
// 它的 DATABASE_URL 與 JWT_SECRET 要和這裡相同。
const external = Boolean(process.env.E2E_BASE_URL);
const PORT = process.env.PORT || '3000';
const baseURL = process.env.E2E_BASE_URL ||= `http://localhost:${PORT}`;
process.env.ALLOWED_ORIGINS ||= baseURL; // 伺服器要知道網站的來源，才能檢查 Passkey 的簽章

export default defineConfig({
  testDir: './tests/e2e',
  globalSetup: './tests/e2e/support/setup.ts',
  // 既有 e2e 測試沿用 *.test.ts（與 tests/lib、tests/integration 一致）。
  testMatch: '**/*.test.ts',
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  retries: process.env.CI ? 1 : 0,
  // CI runner 同時跑兩個 Chromium worker＋axe 掃描會耗盡
  // 記憶體，page.close／browserContext.close 出現 spawn ENOMEM 而讓
  // 無關測試失敗（PR #374 連續兩次、不同測試）。CI 改單 worker，
  // 以較長執行時間換穩定；測試內容與驗收條件不變。
  workers: process.env.CI ? 1 : undefined,
  reporter: process.env.CI ? [['github'], ['html', { open: 'never' }]] : 'list',
  timeout: 30_000,
  expect: { timeout: 10_000 },
  use: {
    baseURL,
    // 預設瀏覽器語系用於穩定日期、畫面及截圖測試。
    locale: 'zh-TW',
    trace: 'retain-on-failure',
    screenshot: 'only-on-failure',
    video: 'retain-on-failure',
    actionTimeout: 15_000,
    navigationTimeout: 30_000,
    // 網站的 service worker 接手後，請求不再經過 page.route，模擬的斷線與錯誤就沒有作用，測試時好時壞。
    // 要測離線頁與快取的地方自己改成 'allow'。
    serviceWorkers: 'block',
  },
  projects: [
    {
      name: 'chromium',
      use: { ...devices['Desktop Chrome'] },
    },
  ],
  webServer: external ? undefined : {
    command: 'npm run build && node tools/e2e-server.mjs',
    url: `${baseURL}/api/health`,
    reuseExistingServer: !process.env.CI,
    timeout: 300_000,
    env: process.env as Record<string, string>,
  },
});
