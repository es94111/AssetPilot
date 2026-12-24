// tests/e2e/import.test.ts — 匯出匯入頁的 CSV 匯入
import type { Locator, Page } from '@playwright/test';
import { test, expect } from './support/fixtures';
import { createE2ETransaction } from './support/testUser';
import { query } from './support/db';

const HEADER = '日期,類型,金額,帳戶,備註\r\n';
const row = (amount: string, note: string) => `2026-01-02,支出,${amount},錢包,${note}\r\n`;

async function openTransactions(page: Page): Promise<Locator> {
  await page.goto('/settings/export');
  const section = page.locator('section').filter({ has: page.getByRole('heading', { name: '交易記錄' }) });
  await expect(section).toBeVisible();
  await page.waitForLoadState('networkidle'); // 靜態網頁先看得到畫面，程式載入之後選檔案才有反應
  return section;
}

const choose = (section: Locator, text: string, name = '交易.csv') =>
  section.locator('input[type=file]').setInputFiles({ name, mimeType: 'text/csv', buffer: Buffer.from('\uFEFF' + text) });

test('成功、略過與錯誤分開顯示，錯誤可以全部展開', async ({ authedPage, testUser }) => {
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 5, note: '已經有', date: '2026-01-02' });
  const section = await openTransactions(authedPage);
  const bad = Array.from({ length: 60 }, (_, i) => row('壞', `錯誤${i}`)).join('');
  await choose(section, '日期,類型,金額,備註\r\n2026-01-02,支出,5,已經有\r\n2026-01-02,支出,7,新的\r\n' + bad.replaceAll(',錢包', ''));

  await expect(section.getByText('匯入成功：1 筆')).toBeVisible();
  await expect(section.getByText('略過（帳本已經有）：1 筆')).toBeVisible();
  await expect(section.getByText('錯誤：60 筆')).toBeVisible();
  await expect(section.getByText('第 8 列：')).toBeVisible();
  await expect(section.getByText('第 9 列：')).toHaveCount(0);

  await section.getByRole('button', { name: '還有 55 筆，全部顯示' }).click();
  const list = section.getByRole('region', { name: '錯誤' });
  await expect(list.getByRole('listitem')).toHaveCount(60);
  await list.getByText('第 63 列：').scrollIntoViewIfNeeded();
  await expect(list.getByText('第 63 列：')).toBeInViewport();
  await section.getByRole('button', { name: '只顯示前 5 筆' }).click();
  await expect(section.getByText('第 63 列：')).toHaveCount(0);
});

test('同一個檔案可以連續選兩次', async ({ authedPage, testUser }) => {
  const section = await openTransactions(authedPage);
  const file = HEADER + row('12', '咖啡');
  await choose(section, file);
  await expect(section.getByText('匯入成功：1 筆')).toBeVisible();
  // 選完就清空，瀏覽器才會把同一個檔案當成新的選擇。
  await expect(section.locator('input[type=file]')).toHaveJSProperty('value', '');
  await choose(section, file);
  await expect(section.getByText('匯入成功：0 筆')).toBeVisible();
  await expect(section.getByText('略過（帳本已經有）：1 筆')).toBeVisible();
  expect(await query('SELECT id FROM transactions WHERE user_id = $1', [testUser.id])).toHaveLength(1);
});

test('匯入失敗時說明原因與下一步', async ({ authedPage }) => {
  const section = await openTransactions(authedPage);
  const alert = section.getByRole('alert');
  const answer = async (respond: Parameters<Page['route']>[1]) => {
    await authedPage.unroute('**/api/transactions/import');
    await authedPage.route('**/api/transactions/import', respond);
    await choose(section, HEADER + row('12', '咖啡'));
  };
  await answer((route) => route.fulfill({ status: 409, json: { error: 'IMPORT_IN_PROGRESS', message: '您已有匯入進行中，請稍候完成後再試' } }));
  await expect(alert).toHaveText('您已有匯入進行中，請稍候完成後再試');
  await answer((route) => route.fulfill({ status: 500, json: { error: '匯入失敗', message: 'terminating connection due to administrator command', failedAt: 'writing' } }));
  await expect(alert).toContainText('資料都沒有寫入');
  await expect(alert).not.toContainText('terminating');
  await answer((route) => route.fulfill({ status: 413, contentType: 'text/html', body: '<h1>413</h1>' }));
  await expect(alert).toContainText('拆成幾個檔案');
  await answer((route) => route.abort('connectionreset'));
  await expect(alert).toContainText('連不上伺服器');
  await answer((route) => route.fulfill({ status: 400, json: { error: '第 3 列含有空字元，檔案可能已經損壞。請用試算表重新另存成 CSV，再匯入一次' } }));
  await expect(alert).toContainText('第 3 列含有空字元');
  await expect(authedPage.getByText('IMPORT_IN_PROGRESS')).toHaveCount(0);

  // 失敗之後再選檔案，舊的訊息要消失。
  await authedPage.unroute('**/api/transactions/import');
  await choose(section, HEADER + row('12', '咖啡'));
  await expect(section.getByText('匯入成功：1 筆')).toBeVisible();
  await expect(alert).toHaveCount(0);
});

test('分號分隔、有千分位的檔案可以直接匯入', async ({ authedPage, testUser }) => {
  const section = await openTransactions(authedPage);
  await choose(section, '日期;類型;金額;帳戶;備註\r\n2026/1/2;支出;1,234.00;錢包;另存的檔案\r\n');
  await expect(section.getByText('匯入成功：1 筆')).toBeVisible();
  expect(await query('SELECT amount::float8 AS amount, date FROM transactions WHERE user_id = $1', [testUser.id])).toEqual([{ amount: 1234, date: '2026-01-02' }]);
});

test('Excel 存成 Big5 的檔案也能匯入', async ({ authedPage, testUser }) => {
  const section = await openTransactions(authedPage);
  // 「日期,類型,金額,備註」與「2026/1/2,支出,"1,234.00",許功蓋」
  const big5 = Buffer.concat([
    Buffer.from('a4e9b4c12cc3feabac2caaf7c3422cb3c6b5f90d0a', 'hex'), Buffer.from('2026/1/2,'), Buffer.from('a4e4a558', 'hex'),
    Buffer.from(',"1,234.00",'), Buffer.from('b35ca55cbb5c', 'hex'), Buffer.from('\r\n'),
  ]);
  await section.locator('input[type=file]').setInputFiles({ name: '交易.csv', mimeType: 'text/csv', buffer: big5 });
  await expect(section.getByText('匯入成功：1 筆')).toBeVisible();
  expect(await query('SELECT amount::float8 AS amount, note FROM transactions WHERE user_id = $1', [testUser.id])).toEqual([{ amount: 1234, note: '許功蓋' }]);
});
