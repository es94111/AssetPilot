// tests/e2e/import.test.ts — 匯出匯入頁的 CSV 匯入
import { readFile } from 'node:fs/promises';
import type { Locator, Page } from '@playwright/test';
import { test, expect } from './support/fixtures';
import { createE2ETransaction } from './support/testUser';
import { createSharedLedger } from './support/api';
import { query } from './support/db';

const HEADER = '日期,類型,金額,帳戶,備註\r\n';
const row = (amount: string, note: string) => `2026-01-02,支出,${amount},錢包,${note}\r\n`;

async function openTransactions(page: Page): Promise<Locator> {
  await page.goto('/settings/export');
  const section = page.getByRole('region', { name: '把試算表或別的 App 的資料放進來' });
  await expect(section).toBeVisible();
  await page.waitForLoadState('networkidle'); // 靜態網頁先看得到畫面，程式載入之後選檔案才有反應
  return section;
}

/** 選檔案，看過預覽再按匯入。 */
async function choose(section: Locator, text: string | Buffer, name = '交易.csv') {
  await section.locator('input[type=file]').setInputFiles({ name, mimeType: 'text/csv', buffer: typeof text === 'string' ? Buffer.from('\uFEFF' + text) : text });
  await expect(section.getByLabel('檔案裡是什麼資料')).toHaveValue('transactions');
  await section.getByRole('button', { name: /^(匯入 \d+ 筆|仍然匯入)$/ }).click();
}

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
  await choose(section, big5);
  await expect(section.getByText('匯入成功：1 筆')).toBeVisible();
  expect(await query('SELECT amount::float8 AS amount, note FROM transactions WHERE user_id = $1', [testUser.id])).toEqual([{ amount: 1234, note: '許功蓋' }]);
});

test('先預覽再匯入，沒成功的可以下載回去改', async ({ authedPage, testUser }) => {
  const section = await openTransactions(authedPage);
  const file = '交易日,花費金額,說明\r\n115/12/24,120,午餐\r\n看不懂,80,=晚餐\r\n';
  await section.locator('input[type=file]').setInputFiles({ name: '別的 App.csv', mimeType: 'text/csv', buffer: Buffer.from(file) });
  // 沒有類型的欄位，選好之前不能匯入，也沒有改到帳。
  await expect(section.getByRole('button', { name: '匯入', exact: true })).toBeDisabled();
  await section.getByLabel('類型').selectOption({ label: '每一筆都是支出' });
  await expect(section.getByRole('heading', { name: '會新增 1 筆' })).toBeVisible();
  await expect(section.getByText('第 3 列：日期看不懂', { exact: false })).toBeVisible();
  expect(await query('SELECT id FROM transactions WHERE user_id = $1', [testUser.id])).toHaveLength(0);

  // 隱藏金額時，預覽也不顯示檔案裡的金額。
  await authedPage.getByRole('button', { name: '隱藏金額' }).click();
  await expect(section.getByRole('table')).toContainText('•••••');
  await expect(section.getByRole('table')).not.toContainText('120');
  await section.getByRole('button', { name: '匯入 1 筆' }).click();
  await expect(section.getByText('匯入成功：1 筆')).toBeVisible();
  expect(await query('SELECT amount::float8 AS amount, date, note, type FROM transactions WHERE user_id = $1', [testUser.id])).toEqual([{ amount: 120, date: '2026-12-24', note: '午餐', type: 'expense' }]);
  const downloading = authedPage.waitForEvent('download');
  await section.getByRole('button', { name: '下載沒成功的 1 列' }).click();
  const saved = await readFile(await (await downloading).path(), 'utf8');
  expect(saved.split('\r\n').slice(0, 2)).toEqual(['\ufeff交易日,花費金額,說明,錯誤原因', "看不懂,80,'=晚餐,日期不存在，或格式不是 YYYY-MM-DD"]);
});

test('檢視者不能匯入，仍然可以匯出', async ({ authedPage, testUser }) => {
  const ledger = await createSharedLedger(authedPage, '家用');
  await query("UPDATE ledger_members SET role = 'viewer' WHERE ledger_id = $1 AND user_id = $2", [ledger.id, testUser.id]);
  await authedPage.addInitScript((id) => localStorage.setItem('assetpilot.active-ledger-id', id), ledger.id);
  await authedPage.goto('/settings/export');
  await expect(authedPage.getByText('你在這本帳本只能查看，所以不能匯入')).toBeVisible();
  await expect(authedPage.getByRole('button', { name: '選擇 CSV 檔案' })).toHaveCount(0);
  await expect(authedPage.getByRole('button', { name: '匯出 CSV：交易記錄' })).toBeEnabled();
});

test('手機字級兩倍時，預覽表格不會把整頁撐寬', async ({ authedPage }) => {
  await authedPage.setViewportSize({ width: 390, height: 844 });
  const section = await openTransactions(authedPage);
  await authedPage.addStyleTag({ content: 'html{font-size:200%!important}' });
  await section.locator('input[type=file]').setInputFiles({ name: '交易.csv', mimeType: 'text/csv', buffer: Buffer.from(HEADER + row('12', '一段很長的備註'.repeat(6))) });
  await expect(section.getByRole('table')).toBeVisible();
  expect(await authedPage.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)).toBeLessThanOrEqual(1);
});

test('讀不到現在的帳戶時不會一直停在比對，也不說會新增哪些', async ({ authedPage: page }) => {
  await page.route((url) => /^\/api\/(accounts|categories|tags)$/.test(url.pathname), (route) => (route.request().method() === 'GET' ? route.fulfill({ status: 503, json: { error: '暫時沒辦法' } }) : route.fallback()));
  const section = await openTransactions(page);
  await section.locator('input[type=file]').setInputFiles({ name: '帳戶.csv', mimeType: 'text/csv', buffer: Buffer.from('\uFEFF帳戶名稱,帳戶類型,初始餘額,幣別\r\n旅行基金,現金,100,TWD\r\n') });
  await expect(section.getByLabel('檔案裡是什麼資料')).toHaveValue('accounts');
  await expect(section.getByRole('heading', { name: '會新增 1 筆' })).toBeVisible();
  await expect(section.getByRole('button', { name: '匯入 1 筆' })).toBeEnabled();
  await section.locator('input[type=file]').setInputFiles({ name: '交易.csv', mimeType: 'text/csv', buffer: Buffer.from('\uFEFF' + HEADER + row('12', '咖啡')) });
  await expect(section.getByLabel('檔案裡是什麼資料')).toHaveValue('transactions');
  await expect(section.getByRole('button', { name: '匯入 1 筆' })).toBeEnabled();
  await expect(section.getByText('錢包', { exact: true })).toHaveCount(1); // 只在前幾筆的表格裡
});

test('帳本晚一點才讀到時，選好的檔案不會不見', async ({ authedPage: page }) => {
  await page.route('**/api/ledgers', async (route) => { await new Promise((done) => setTimeout(done, 2500)); await route.continue(); });
  await page.goto('/settings/export');
  await expect(page.getByRole('region', { name: '拿去試算表看' })).toBeVisible();
  const section = page.getByRole('region', { name: '把試算表或別的 App 的資料放進來' });
  await section.locator('input[type=file]').setInputFiles({ name: '交易.csv', mimeType: 'text/csv', buffer: Buffer.from(HEADER + row('12', '咖啡')) });
  await expect(section.getByRole('heading', { name: '會新增 1 筆' })).toBeVisible();
  await page.waitForTimeout(1500);
  await expect(section.getByText('交易.csv')).toBeVisible();
});
