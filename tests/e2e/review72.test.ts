// tests/e2e/review72.test.ts — 第二批新頁面的審查：每一個測試證明一個問題，修好以前會失敗。
import type { Page } from '@playwright/test';
import { callApi, importInvoice } from './support/api';
import { query, setAdminRole } from './support/db';
import { expect, test } from './support/fixtures';
import { createE2ETransaction } from './support/testUser';

const booked = (userId: string) => query<{ note: string }>('SELECT note FROM transactions WHERE user_id = $1 ORDER BY note', [userId]);

/** 第一次新增其實已經寫進資料庫，只是回應沒有回來。 */
async function loseFirstSave(page: Page) {
  let lost = false;
  await page.route('**/api/transactions', async (route) => {
    if (route.request().method() !== 'POST' || lost) return route.fallback();
    lost = true;
    await route.fetch();
    return route.abort('connectionreset');
  });
}

test('匯入：備註裡有一個引號（24" 螢幕）時，後面的交易不能不見又顯示成功', async ({ authedPage: page, testUser }) => {
  await page.goto('/settings/export');
  const section = page.getByRole('region', { name: '把試算表或別的 App 的資料放進來' });
  await expect(section).toBeVisible();
  await page.waitForLoadState('networkidle');
  const file = '日期,類型,金額,備註\r\n2026-01-02,支出,5000,24" 螢幕\r\n2026-01-03,支出,60,早餐\r\n2026-01-04,支出,70,午餐\r\n';
  await section.locator('input[type=file]').setInputFiles({ name: '交易.csv', mimeType: 'text/csv', buffer: Buffer.from(file) });
  await section.getByRole('button', { name: /^匯入 \d+ 筆$/ }).click();
  await expect(section.getByText(/匯入成功：\d+ 筆/)).toBeVisible();
  expect((await booked(testUser.id)).map(({ note }) => note)).toEqual(['24" 螢幕', '午餐', '早餐']);
});

test('對帳補記：回應遺失後關掉再打開補記，不能記成兩筆', async ({ authedPage: page, testUser }) => {
  const { id } = await callApi<{ id: string }>(page, 'POST', '/api/accounts', { name: '台新', category: 'bank', initialBalance: 0, currency: 'TWD' });
  await page.goto(`/finance/reconciliation?accountId=${id}`);
  await page.locator('input[type=file]').first().setInputFiles({ name: '台新.csv', mimeType: 'text/csv', buffer: Buffer.from('交易日期,摘要,支出金額,存入金額\n2026/11/09,利息,,20\n') });
  await page.getByRole('button', { name: '開始比對' }).click();
  await loseFirstSave(page);
  const add = page.getByRole('button', { name: '補記這一筆：利息' }), sheet = page.getByRole('dialog', { name: '補記一筆收入' });
  await add.click();
  await sheet.getByRole('button', { name: '存好' }).click();
  await expect(sheet.getByRole('alert')).toContainText('不確定有沒有存好');
  expect(await booked(testUser.id)).toHaveLength(1);

  await sheet.getByRole('button', { name: '取消' }).click();
  await expect(sheet).toHaveCount(0);
  await add.click();
  await sheet.getByRole('button', { name: '存好' }).click();
  await expect(sheet).toHaveCount(0);
  expect(await booked(testUser.id)).toHaveLength(1);
});

test('發票記成新的一筆：回應遺失後取消再重來，不能記成兩筆', async ({ authedPage: page, testUser }) => {
  await importInvoice(testUser.id, { number: 'AB12345678', issueDate: '2026-12-20', seller: '全聯', total: 185, items: [{ name: '鮮乳', quantity: '1', unitPrice: '185', subtotal: '185' }] });
  await page.goto('/finance/invoices');
  await page.getByRole('button', { name: '開始確認' }).click();
  const panel = page.getByRole('complementary', { name: '確認發票' });
  await loseFirstSave(page);
  await panel.getByRole('button', { name: '記成新的一筆' }).click();
  await panel.getByRole('button', { name: '存好並綁定' }).click();
  await expect(panel.getByRole('alert')).toContainText('不確定有沒有記好');
  expect(await booked(testUser.id)).toHaveLength(1);

  await panel.getByRole('button', { name: '取消' }).click();
  await panel.getByRole('button', { name: '記成新的一筆' }).click();
  await panel.getByRole('button', { name: '存好並綁定' }).click();
  await expect(page.getByRole('heading', { name: '發票都對好了' })).toBeVisible();
  expect(await booked(testUser.id)).toHaveLength(1);
});

test('對帳：這次沒有送到時，不能把剛才另一個帳戶的同名檔案當成這次的結果', async ({ authedPage: page, testUser }) => {
  const make = (name: string) => callApi<{ id: string }>(page, 'POST', '/api/accounts', { name, category: 'bank', initialBalance: 0, currency: 'TWD' });
  const wrong = await make('台新'), right = await make('國泰');
  const tx = await createE2ETransaction(testUser.id, { date: '2026-11-03', amount: 185, note: '全聯' });
  await query('UPDATE transactions SET account_id = $2 WHERE id = $1', [tx, wrong.id]);
  const compare = async (accountId: string) => {
    await page.goto(`/finance/reconciliation?accountId=${accountId}`);
    await expect(page.getByLabel('是哪個帳戶的明細')).toHaveValue(accountId);
    await page.locator('input[type=file]').first().setInputFiles({ name: '明細.csv', mimeType: 'text/csv', buffer: Buffer.from('交易日期,摘要,支出金額,存入金額\n2026/11/03,全聯,185,\n') });
    await page.getByRole('button', { name: '開始比對' }).click();
  };
  await compare(wrong.id);
  await expect(page.getByRole('heading', { name: '帳上和銀行完全一致' })).toBeVisible();

  await page.route('**/api/reconciliation/import', (route) => route.abort('connectionreset'));
  await compare(right.id);
  await expect(page.getByRole('heading', { name: '帳上和銀行完全一致' }).or(page.getByText('不確定有沒有比對完成', { exact: false })).first()).toBeVisible();
  await expect(page.getByRole('heading', { name: '帳上和銀行完全一致' })).toHaveCount(0);
});

const CLOUD = { configured: true, bucket: 'backup', prefix: 'daily', region: 'eu-central-1', endpoint: 'https://s3.example', missing: [] };
const timedOut = { status: 504, contentType: 'text/html', body: '<html><body>504 Gateway Time-out</body></html>' };

test('雲端備份上傳到一半逾時（504）：不能說失敗，要說不確定', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  await page.route('**/api/database/mega-s4', (route) => route.fulfill(route.request().method() === 'POST' ? timedOut : { json: CLOUD }));
  await page.goto('/settings/export');
  await page.getByRole('button', { name: '上傳一份備份' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByLabel('備份密語').fill('correct horse battery staple');
  await dialog.getByLabel('再次輸入密語').fill('correct horse battery staple');
  await dialog.getByRole('button', { name: '上傳備份' }).click();
  await expect(dialog.getByRole('alert')).toBeVisible();
  await expect(dialog.getByRole('alert')).toContainText('不確定');
});

test('雲端備份設定存檔逾時（504）：不能說失敗，要說不確定', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  await page.route('**/api/database/mega-s4', (route) => route.fulfill(route.request().method() === 'PUT' ? timedOut : { json: CLOUD }));
  await page.goto('/settings/export');
  const card = page.getByRole('region', { name: /MEGA/ });
  await card.getByRole('button', { name: '設定', exact: true }).click();
  await card.getByLabel('Prefix').fill('weekly');
  await card.getByRole('button', { name: '儲存設定' }).click();
  await expect(card.getByRole('alert')).toBeVisible();
  await expect(card.getByRole('alert')).toContainText('不確定');
});

test('復原碼還沒存好時按上一頁，要先問，不能直接消失', async ({ authedPage: page }) => {
  await page.goto('/settings');
  await page.locator('a[href="/settings/account"]:visible').first().click();
  await expect(page).toHaveURL(/\/settings\/account$/);
  // 畫面怎麼顯示只看伺服器的回應，不必真的產生。
  await page.route('**/api/account/recovery-codes', (route) => (route.request().method() === 'POST' ? route.fulfill({ json: { codes: ['AAAA-BBBB-CCCC-DDDD'] } }) : route.fallback()));
  await page.getByRole('button', { name: '產生復原碼', exact: true }).click();
  await expect(page.getByText('AAAA-BBBB-CCCC-DDDD')).toBeVisible();
  page.on('dialog', (dialog) => void dialog.dismiss());
  await page.evaluate(() => window.history.back());
  await page.waitForTimeout(1500);
  await expect(page.getByText('AAAA-BBBB-CCCC-DDDD')).toBeVisible();
});

test('API 權杖還沒複製時按上一頁，要先問，不能直接消失', async ({ authedPage: page }) => {
  await page.goto('/settings');
  await page.locator('a[href="/settings/api-integration"]:visible').first().click();
  await page.getByRole('button', { name: '新增權杖' }).click();
  const form = page.getByRole('dialog', { name: '新增權杖' });
  await form.getByLabel('名稱').fill('家裡的自動化');
  await form.getByRole('button', { name: '建立權杖' }).click();
  const once = page.getByRole('dialog', { name: '權杖建好了，現在就複製' });
  await expect(once).toBeVisible();
  page.on('dialog', (dialog) => void dialog.dismiss());
  await page.evaluate(() => window.history.back());
  await page.waitForTimeout(1500);
  await expect(once).toBeVisible();
});

test('定期寄送報表：新增時沒收到回應，照按鈕說的「再試一次」，不能變成寄兩封', async ({ authedPage: page }) => {
  await page.goto('/settings/notifications');
  let lost = false;
  await page.route('**/api/user/report-schedules', async (route) => {
    if (route.request().method() !== 'POST' || lost) return route.fallback();
    lost = true;
    await route.fetch();
    return route.abort('connectionreset');
  });
  await page.getByRole('button', { name: '新增寄送' }).click();
  const sheet = page.getByRole('dialog');
  await sheet.getByRole('button', { name: '存好' }).click();
  await expect(sheet.getByRole('alert')).toContainText('不確定有沒有改好');
  expect(await callApi<unknown[]>(page, 'GET', '/api/user/report-schedules')).toHaveLength(1);
  await sheet.getByRole('button', { name: '再試一次' }).click();
  await page.waitForTimeout(1500);
  expect(await callApi<unknown[]>(page, 'GET', '/api/user/report-schedules')).toHaveLength(1);
});

test('補記：改過內容再存，留下最後的內容。復原以後再補記，是新的一筆', async ({ authedPage: page, testUser }) => {
  const { id } = await callApi<{ id: string }>(page, 'POST', '/api/accounts', { name: '台新', category: 'bank', initialBalance: 0, currency: 'TWD' });
  await page.goto(`/finance/reconciliation?accountId=${id}`);
  await page.locator('input[type=file]').first().setInputFiles({ name: '台新.csv', mimeType: 'text/csv', buffer: Buffer.from('交易日期,摘要,支出金額,存入金額\n2026/11/09,利息,,20\n') });
  await page.getByRole('button', { name: '開始比對' }).click();
  await loseFirstSave(page);
  const add = page.getByRole('button', { name: '補記這一筆：利息' }), sheet = page.getByRole('dialog', { name: '補記一筆收入' });
  await add.click();
  await sheet.getByRole('button', { name: '存好' }).click();
  await expect(sheet.getByRole('alert')).toContainText('不確定有沒有存好');
  await sheet.getByRole('button', { name: '取消' }).click();
  await add.click();
  await sheet.getByLabel('備註').fill('十一月利息');
  await sheet.getByRole('button', { name: '存好' }).click();
  await expect(sheet).toHaveCount(0);
  expect((await booked(testUser.id)).map(({ note }) => note)).toEqual(['十一月利息']);

  await page.getByRole('button', { name: '復原', exact: true }).click();
  await expect(add).toBeVisible();
  expect(await booked(testUser.id)).toHaveLength(0);
  await add.click();
  await sheet.getByRole('button', { name: '存好' }).click();
  await expect(sheet).toHaveCount(0);
  expect((await booked(testUser.id)).map(({ note }) => note)).toEqual(['利息']);
});

test('匯入：同名的欄位在預覽看得到，錯開的列與沒關的引號說得出第幾列', async ({ authedPage: page, testUser }) => {
  await page.goto('/settings/export');
  const section = page.getByRole('region', { name: '把試算表或別的 App 的資料放進來' });
  await expect(section).toBeVisible();
  await page.waitForLoadState('networkidle');
  const choose = (text: string) => section.locator('input[type=file]').setInputFiles({ name: '交易.csv', mimeType: 'text/csv', buffer: Buffer.from(text) });
  await choose('日期,類型,金額,備註\n2026-01-02,支出,5,"24 吋\n2026-01-03,支出,60,早餐\n');
  await expect(section.getByRole('alert')).toContainText('第 2 列有引號沒有關起來');
  await expect(section.getByRole('button', { name: /^匯入/ })).toHaveCount(0);

  await choose('日期,類型,金額,備註,備註\n2026-01-02,支出,5,全聯,發票已兌\n2026-01-03,支出,60,早餐,\n2026-01-04,支出,70,全聯,內湖,多的\n');
  await expect(section.getByText('「備註 (2)」，例如：發票已兌')).toBeVisible();
  await expect(section.getByText('不會匯入的欄位：備註 (2)', { exact: false })).toBeVisible();
  await expect(section.getByText('第 4 列：格子比標題多', { exact: false })).toBeVisible();
  await section.getByText('欄位對應', { exact: true }).click();
  await section.getByRole('combobox', { name: /^備註/ }).selectOption('備註 (2)');
  await section.getByRole('button', { name: '匯入 2 筆' }).click();
  await expect(section.getByText('匯入成功：2 筆')).toBeVisible();
  await expect(section.getByText('錯誤：1 筆')).toBeVisible();
  expect((await booked(testUser.id)).map(({ note }) => note)).toEqual(['', '發票已兌']);
});

test('資料包與整站備份：太大的不上傳，傳到一半斷線說沒有做，少了照片要提醒', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  let sent = 0;
  let answer: 'cut' | 'big' = 'cut';
  for (const url of ['**/api/database/import', '**/api/account/data-bundle']) {
    await page.route(url, (route) => {
      if (route.request().method() === 'GET') return route.fulfill({ body: 'PK', contentType: 'application/zip', headers: { 'X-AssetPilot-Missing-Photos': '2' } });
      sent += 1;
      return answer === 'cut' ? route.abort('connectionreset') : route.fulfill({ status: 413, contentType: 'text/html', body: '<html>413</html>' });
    });
  }
  await page.goto('/settings/export');
  const bundle = page.getByRole('region', { name: '備份我的資料' });
  await bundle.getByRole('button', { name: '下載我的資料' }).click();
  await expect(bundle.getByText('有 2 張照片暫時讀不到，沒有放進備份檔。請稍後再下載一次。')).toBeVisible();

  const restore = async () => {
    await bundle.locator('input[type=file]').setInputFiles({ name: '我的.zip', mimeType: 'application/zip', buffer: Buffer.from('PK') });
    await page.getByRole('dialog').getByRole('button', { name: '補回資料' }).click();
  };
  await restore();
  await expect(bundle.getByRole('alert')).toContainText('檔案還沒傳完就斷線了，沒有補回任何資料。');
  answer = 'big';
  await restore();
  await expect(bundle.getByRole('alert')).toContainText('檔案超過上傳限制。補回資料的檔案上限為 200 MB。');
  expect(sent).toBe(2);

  // 填好的密語留著，可以直接再按一次。
  answer = 'cut';
  await page.locator('input[accept=".apb,.sql"]').setInputFiles({ name: 'a.apb', mimeType: 'application/octet-stream', buffer: Buffer.from('APB1') });
  const dialog = page.getByRole('dialog');
  await dialog.getByLabel('備份密語').fill('correct horse battery staple');
  await dialog.getByLabel('輸入「還原」才能繼續').fill('還原');
  await dialog.getByRole('button', { name: '還原整個網站' }).click();
  await expect(dialog.getByText('備份沒有傳完，所以沒有還原，資料沒有改變')).toBeVisible();
  await expect(dialog.getByLabel('備份密語')).toHaveValue('correct horse battery staple');
  await expect(dialog.getByRole('button', { name: '還原整個網站' })).toBeEnabled();
});

test('還原、Restic 與個人資料包逾時（504）：都說不確定，並告訴人怎麼確認', async ({ authedPage: page, testUser }) => {
  await setAdminRole(testUser.id, 'super');
  const settings = { enabled: false, intervalHours: 6, retentionDays: 14, minimumSnapshots: 8 };
  await page.route('**/api/database/restic', (route) => route.fulfill(route.request().method() === 'GET' ? { json: { configured: true, settings, nextRunAt: null, lastSuccess: null, lastRun: null } } : timedOut));
  await page.route('**/api/database/import', (route) => route.fulfill(timedOut));
  await page.route('**/api/account/data-bundle', (route) => route.fulfill(timedOut));
  await page.goto('/settings/export');
  const restic = page.getByRole('region', { name: 'Restic 定期備份' });
  await restic.getByRole('button', { name: '立即備份' }).click();
  await expect(restic.getByRole('alert')).toContainText('不確定有沒有排進去');
  // 讀得到現在的條件時，直接說有沒有存好，不必讓人猜。
  await restic.getByLabel('保留天數').fill('21');
  await restic.getByRole('button', { name: '儲存備份條件' }).click();
  await expect(restic.getByRole('alert')).toContainText('伺服器現在還是原本的條件');
  settings.retentionDays = 21;
  await restic.getByRole('button', { name: '儲存備份條件' }).click();
  await expect(restic.getByText('已儲存備份條件。')).toBeVisible();

  const bundle = page.getByRole('region', { name: '備份我的資料' });
  await bundle.locator('input[type=file]').setInputFiles({ name: '我的.zip', mimeType: 'application/zip', buffer: Buffer.from('PK') });
  await page.getByRole('dialog').getByRole('button', { name: '補回資料' }).click();
  await expect(bundle.getByRole('alert')).toContainText('不確定有沒有補完');

  await page.locator('input[accept=".apb,.sql"]').setInputFiles({ name: 'old.sql', mimeType: 'application/sql', buffer: Buffer.from('-- AssetPilot') });
  const dialog = page.getByRole('dialog');
  await dialog.getByLabel('備份密語').fill('correct horse battery staple');
  await dialog.getByLabel('再次輸入密語').fill('correct horse battery staple');
  await dialog.getByLabel('輸入「還原」才能繼續').fill('還原');
  await dialog.getByRole('button', { name: '還原整個網站' }).click();
  await expect(page.getByRole('region', { name: '備份整個網站' }).getByRole('alert')).toContainText('先不要再還原一次');
});
