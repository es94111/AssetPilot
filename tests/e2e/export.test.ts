// tests/e2e/export.test.ts — 匯出（issue #264、#261）
import { test, expect } from './support/fixtures';
import { createE2ETransaction } from './support/testUser';
import { getDB } from '../../lib/db';

test('user can export transactions as CSV', async ({ authedPage, testUser }) => {
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 999, note: 'E2E 匯出測試' });

  await authedPage.goto('/settings/export');
  await expect(authedPage.getByRole('heading', { name: '資料匯出匯入' }).first()).toBeVisible();
  await expect(authedPage.getByRole('heading', { name: 'Restic 定期備份' })).toHaveCount(0);

  const transactionsSection = authedPage.locator('section').filter({ hasText: '交易記錄' }).first();
  const downloadPromise = authedPage.waitForEvent('download');
  await transactionsSection.getByRole('button', { name: '匯出 CSV' }).click();
  const download = await downloadPromise;

  expect(download.suggestedFilename()).toMatch(/\.csv$/i);
  const path = await download.path();
  expect(path).toBeTruthy();
});

test('super admin can configure and start Restic from the data transfer page', async ({ authedPage, testUser }) => {
  getDB().run("UPDATE users SET is_admin = 1, admin_role = 'super' WHERE id = ?", [testUser.id]);
  let settings = { enabled: false, intervalHours: 6, retentionDays: 14, minimumSnapshots: 8 };
  let queued = false;
  await authedPage.route('**/api/database/restic', async route => {
    const method = route.request().method();
    if (method === 'POST') {
      queued = true;
      await route.fulfill({ status: 202, json: { status: 'queued' } });
      return;
    }
    if (method === 'PUT') settings = route.request().postDataJSON();
    await route.fulfill({ json: {
      configured: true, settings, nextRunAt: null, lastSuccess: null,
      lastRun: queued ? { status: 'queued' } : null,
    } });
  });
  await authedPage.goto('/settings/export');
  const panel = authedPage.getByRole('region', { name: 'Restic 定期備份' });
  await expect(panel.getByLabel('保留天數')).toHaveValue('14');
  await expect(panel.getByLabel('最低保留份數')).toHaveValue('8');
  await panel.getByRole('checkbox', { name: '啟用自動備份' }).check();
  await panel.getByLabel('保留天數').fill('21');
  await panel.getByLabel('最低保留份數').fill('10');
  await panel.getByRole('button', { name: '儲存備份條件' }).click();
  await expect(panel.getByText('已儲存備份條件。')).toBeVisible();
  expect(settings).toEqual({ enabled: true, intervalHours: 6, retentionDays: 21, minimumSnapshots: 10 });
  await panel.getByRole('button', { name: '立即備份' }).click();
  await expect(panel.getByText('等待執行')).toBeVisible();
  await expect(panel.getByRole('button', { name: '立即備份' })).toBeDisabled();
});

test('user can export transactions as XLSX', async ({ authedPage, testUser }) => {
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 1234.56, note: "=E2E 匯出測試" });
  await authedPage.addInitScript(() => {
    const testWindow = window as typeof window & { __xlsxBytes?: number; __xlsxName?: string };
    Object.defineProperty(window, 'showSaveFilePicker', {
      configurable: true,
      value: async (options: { suggestedName?: string }) => {
        testWindow.__xlsxName = options.suggestedName;
        testWindow.__xlsxBytes = 0;
        return {
          createWritable: async () => new WritableStream<Uint8Array>({
            write: (chunk) => { testWindow.__xlsxBytes = (testWindow.__xlsxBytes || 0) + chunk.byteLength; },
          }),
        };
      },
    });
  });

  await authedPage.goto('/settings/export');
  await expect(authedPage.getByRole('heading', { name: '資料匯出匯入' }).first()).toBeVisible();

  // 匯出頁可選擇 CSV 或 XLSX。
  await authedPage.getByLabel('匯出格式').selectOption('xlsx');

  const transactionsSection = authedPage.locator('section').filter({ hasText: '交易記錄' }).first();
  await transactionsSection.getByRole('button', { name: '匯出 Excel' }).click();

  await expect.poll(() => authedPage.evaluate(() => (window as typeof window & { __xlsxBytes?: number }).__xlsxBytes || 0)).toBeGreaterThan(0);
  const suggestedName = await authedPage.evaluate(() => (window as typeof window & { __xlsxName?: string }).__xlsxName || '');
  expect(suggestedName).toMatch(/^transactions-\d{8}\.xlsx$/);
});
