// tests/e2e/error-report.test.ts — 錯誤回報：網站啟用時才下載套件，啟動途中的錯誤也不會漏掉
import { test, expect } from './support/fixtures';

const CONFIG = { dsn: 'https://public@o1.ingest.sentry.io/1', environment: 'test', tracesSampleRate: 0 };

test('errors are reported through this site, including the ones before the reporter is ready', async ({ authedPage: page }) => {
  const reports: string[] = [];
  await page.route('**/monitoring**', (route) => { reports.push(route.request().postDataBuffer()?.toString('utf8') ?? ''); return route.fulfill({ json: {} }); });
  let release = () => {};
  const held = new Promise<void>((resolve) => { release = resolve; });
  await page.route('**/api/sentry-config', async (route) => { await held; await route.fulfill({ json: CONFIG }); });
  const fail = (message: string) => page.evaluate((text) => { setTimeout(() => { throw new Error(text); }); }, message);

  await page.goto('/more');
  await expect(page.getByRole('heading', { level: 1 })).toBeVisible();
  await fail('before-ready');
  await page.waitForTimeout(200);
  expect(reports).toHaveLength(0);
  release();
  await expect.poll(() => reports.join('\n')).toContain('before-ready');
  await fail('after-ready');
  await expect.poll(() => reports.join('\n')).toContain('after-ready');
  // 財務資料不能跟著出去。
  expect(reports.join('\n')).not.toContain('authToken');
});

test('a site without error reporting never downloads the reporter', async ({ authedPage: page }) => {
  await page.goto('/more');
  await page.waitForLoadState('networkidle');
  expect(await page.evaluate(() => '__SENTRY__' in window)).toBe(false);
});
