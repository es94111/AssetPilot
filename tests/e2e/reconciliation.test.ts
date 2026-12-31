// tests/e2e/reconciliation.test.ts — 對帳頁：先說差多少，再列出差在哪幾筆
import type { Page } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { callApi, createSharedLedger } from './support/api';
import { query } from './support/db';
import { test, expect } from './support/fixtures';
import { createE2ETransaction } from './support/testUser';
import { forceTheme } from './support/theme';

const HEAD = '戶名,測試\n交易日期,摘要,支出金額,存入金額\n';

/** 一個銀行帳戶，帳上有全聯 185、計程車 240、早餐 65。 */
async function seed(page: Page, userId: string) {
  const { id } = await callApi<{ id: string }>(page, 'POST', '/api/accounts', { name: '台新', category: 'bank', initialBalance: 0, currency: 'TWD' });
  for (const [date, amount, note] of [['2026-11-03', 185, '全聯'], ['2026-11-05', 240, '計程車'], ['2026-11-07', 65, '早餐']] as const) {
    const tx = await createE2ETransaction(userId, { date, amount, note });
    await query('UPDATE transactions SET account_id = $2 WHERE id = $1', [tx, id]);
  }
  return id;
}
const pick = (page: Page, text: string, name = '台新.csv') => page.locator('input[type=file]').first().setInputFiles({ name, mimeType: 'text/csv', buffer: Buffer.from(text) });
const compare = (page: Page) => page.getByRole('button', { name: '開始比對' }).click();

test('從帳戶頁帶入帳戶，找出差額、補記、改金額、標示，最後完成並能重新打開', async ({ authedPage: page, testUser }) => {
  const account = await seed(page, testUser.id);
  await page.goto('/finance/accounts');
  await page.getByRole('button', { name: /台新/ }).or(page.getByRole('link', { name: /台新/ })).first().click();
  await page.locator('a[href^="/finance/reconciliation"]').click();
  await expect(page.getByLabel('是哪個帳戶的明細')).toHaveValue(account);

  await pick(page, `${HEAD}2026/11/03,全聯福利中心,185,\n2026/11/05,台灣大車隊,320,\n2026/11/09,利息,,20\n合計,,505,20\n`);
  await expect(page.getByRole('heading', { name: '讀到 3 筆' })).toBeVisible();
  // 看不懂的列要自己決定略過，才能送出。
  await expect(page.getByRole('button', { name: '開始比對' })).toBeDisabled();
  await page.getByRole('checkbox', { name: /略過這 1 列/ }).check();
  await compare(page);

  // 計程車少記 80（帳上多），早餐銀行沒有（帳上少 65），利息沒記（帳上少 20）。
  await expect(page.getByRole('heading', { name: '帳上比銀行少 5 元' })).toBeVisible();
  await expect(page.getByText('對上了 1 筆')).toBeVisible();
  await page.getByRole('button', { name: '補記這一筆：利息' }).click();
  const sheet = page.getByRole('dialog', { name: '補記一筆收入' });
  await expect(sheet.getByLabel('帳戶')).toHaveValue(account);
  await sheet.getByRole('button', { name: '存好' }).click();
  await expect(page.getByRole('heading', { name: '帳上比銀行多 15 元' })).toBeVisible();
  expect(await query("SELECT amount::float8 AS amount, type, date, account_id FROM transactions WHERE user_id = $1 AND note = '利息'", [testUser.id])).toEqual([{ amount: 20, type: 'income', date: '2026-11-09', account_id: account }]);

  // 去改這一筆，改好回來會自己認出來。
  await page.getByRole('link', { name: '去改這一筆：台灣大車隊' }).click();
  await expect(page).toHaveURL(/finance\/transactions\?tx=/);
  await query("UPDATE transactions SET amount = 320, original_amount = 320, twd_amount = 320 WHERE user_id = $1 AND note = '計程車'", [testUser.id]);
  await page.goBack();
  await expect(page.getByText('帳上已經改好')).toBeVisible();
  await expect(page.getByRole('heading', { name: '帳上比銀行少 65 元' })).toBeVisible();
  await page.getByRole('button', { name: /^標示沒問題/ }).click();
  await page.getByRole('button', { name: '完成對帳' }).click();
  await expect(page.getByText('這一期對完了')).toBeVisible();

  await page.getByRole('button', { name: '歷次對帳' }).click();
  await page.getByRole('button', { name: /台新\.csv.*已完成/ }).click();
  await expect(page.getByText('這一期對完了')).toBeVisible();
  await expect(page.getByText('明細第 5 列', { exact: false })).toBeVisible(); // 利息在原檔的第 5 列
});

test('存好的格式下次自動使用，沒有標題列和民國年也能比對', async ({ authedPage: page, testUser }) => {
  const account = await seed(page, testUser.id);
  await page.goto(`/finance/reconciliation?accountId=${account}`);
  await pick(page, '115/11/03,全聯,-185\n115/11/05,計程車,-240\n115/11/07,早餐,-65\n');
  // 認不出哪一欄是金額時先打開設定，不讓人猜為什麼不能按。
  await expect(page.getByText('還不知道哪一欄是金額', { exact: false })).toBeVisible();
  await page.getByLabel('金額欄', { exact: true }).selectOption({ label: '第 3 欄' });
  await page.getByLabel('把這個格式存起來').fill('台新網銀');
  await page.getByRole('button', { name: '存好格式' }).click();
  await expect(page.getByText('存好格式「台新網銀」')).toBeVisible();
  await compare(page);
  await expect(page.getByRole('heading', { name: '帳上和銀行完全一致' })).toBeVisible();

  await page.goto(`/finance/reconciliation?accountId=${account}`);
  await expect(page.getByRole('button', { name: /完全一致/ })).toBeVisible();
  await page.waitForLoadState('networkidle');
  await pick(page, '115/11/03,全聯,-185\n');
  await expect(page.getByText('用了「台新網銀」')).toBeVisible();
  await page.getByText('檔案格式', { exact: true }).click();
  await page.getByRole('button', { name: '刪除這個格式' }).click();
  await page.getByRole('dialog').getByRole('button', { name: '刪除', exact: true }).click();
  await expect(page.getByText('已刪除格式「台新網銀」')).toBeVisible();
});

test('標題前面有很多列說明、沒有標題列的檔案，都能存成格式並比對', async ({ authedPage: page, testUser }) => {
  const account = await seed(page, testUser.id);
  const bodies: { content: string; profile: { skipRows: number; hasHeader: boolean } }[] = [];
  page.on('request', (request) => { if (request.method() === 'POST' && request.url().endsWith('/api/reconciliation/import')) bodies.push(request.postDataJSON()); });
  const rows = '2026/11/03,全聯,-185\n2026/11/05,計程車,-240\n2026/11/07,早餐,-65\n';
  for (const [name, text, skipRows, hasHeader] of [
    ['很多說明', `戶名：測試\n帳號：123\n幣別：台幣\n查詢期間：11 月\n日期,摘要,金額\n${rows}`, 4, true],
    ['沒有標題', `戶名：測試\n帳號：123\n幣別：台幣\n${rows}`, 3, false],
  ] as const) {
    await page.goto(`/finance/reconciliation?accountId=${account}`);
    await page.waitForLoadState('networkidle');
    await pick(page, text);
    if (hasHeader) await page.getByText('檔案格式', { exact: true }).click();
    else await page.getByLabel('金額欄', { exact: true }).selectOption({ label: '第 3 欄' });
    await page.getByLabel('把這個格式存起來').fill(name);
    await page.getByRole('button', { name: '存好格式' }).click();
    await expect(page.getByText(`存好格式「${name}」`)).toBeVisible();
    await compare(page);
    await expect(page.getByRole('heading', { name: '帳上和銀行完全一致' })).toBeVisible();
    // 伺服器讀得懂，送的是原本的檔案。
    expect(bodies.at(-1)).toMatchObject({ content: text, profile: { skipRows, hasHeader } });
    const { profiles } = await callApi<{ profiles: { name: string; profile: object }[] }>(page, 'GET', '/api/reconciliation/profiles');
    expect(profiles.find((saved) => saved.name === name)?.profile).toMatchObject({ skipRows, hasHeader });
  }
});

test('回應遺失時直接打開已經比對好的結果，伺服器拒絕時列出哪一列', async ({ authedPage: page, testUser }) => {
  const account = await seed(page, testUser.id);
  await page.goto(`/finance/reconciliation?accountId=${account}`);
  const file = `${HEAD}2026/11/03,全聯,185,\n2026/11/07,早餐,65,\n`;
  await page.route('**/api/reconciliation/import', (route) => route.fulfill({ status: 400, json: { error: '有 1 列無法解析', errors: [{ line: 4, reason: '日期無法解析：abc' }] } }));
  await pick(page, file);
  await compare(page);
  await expect(page.getByRole('alert').filter({ hasText: '第 4 列：日期無法解析：abc' })).toBeVisible();
  await page.unroute('**/api/reconciliation/import');
  await page.route('**/api/reconciliation/import', async (route) => { await route.fetch(); await route.abort('connectionreset'); });
  await compare(page);
  await expect(page.getByRole('heading', { name: '帳上比銀行少 240 元' })).toBeVisible();
  expect((await callApi<{ sessions: unknown[] }>(page, 'GET', '/api/reconciliation/sessions')).sessions).toHaveLength(1);
});

test('帳戶還在讀的時候先不能比對，讀好以後沒有留下錯誤', async ({ authedPage: page, testUser }) => {
  const account = await seed(page, testUser.id);
  let go = () => {};
  const held = new Promise<void>((done) => { go = done; });
  await page.route((url) => url.pathname === '/api/accounts', async (route) => { await held; await route.fallback(); });
  await page.goto(`/finance/reconciliation?accountId=${account}`);
  await pick(page, `${HEAD}2026/11/03,全聯,185,\n`);
  await expect(page.getByText('讀到 1 筆')).toBeVisible();
  await expect(page.getByRole('button', { name: '開始比對' })).toBeDisabled();
  go();
  await expect(page.getByLabel('是哪個帳戶的明細')).toHaveValue(account);
  await expect(page.getByRole('button', { name: '開始比對' })).toBeEnabled();
  await expect(page.getByText('選擇這份明細是哪個帳戶的。')).toHaveCount(0);
});

test('先選檔案、後選信用卡，正負號照信用卡重新判斷，改過的格式不動', async ({ authedPage: page }) => {
  await callApi(page, 'POST', '/api/accounts', { name: '現金回饋卡', category: 'credit_card', initialBalance: 0, currency: 'TWD' });
  await page.goto('/finance/reconciliation');
  await pick(page, '日期,說明,金額\n2026/12/01,超商,65\n2026/12/02,退款,-20\n');
  await expect(page.getByText('+65', { exact: true })).toBeVisible();
  await page.getByLabel('是哪個帳戶的明細').selectOption({ label: '現金回饋卡' });
  await expect(page.getByText('−65', { exact: true })).toBeVisible();
  await expect(page.getByText('+20', { exact: true })).toBeVisible();
});

test('格式存好以後再選信用卡，正負號照存好的', async ({ authedPage: page }) => {
  await callApi(page, 'POST', '/api/accounts', { name: '現金回饋卡', category: 'credit_card', initialBalance: 0, currency: 'TWD' });
  await page.goto('/finance/reconciliation');
  await pick(page, '日期,說明,金額\n2026/12/01,超商,65\n2026/12/02,退款,-20\n');
  await page.getByText('檔案格式', { exact: true }).click();
  await page.getByLabel('把這個格式存起來').fill('我的銀行');
  await page.getByRole('button', { name: '存好格式' }).click();
  await expect(page.getByLabel('存好的格式')).toHaveValue(/.+/);
  await page.getByLabel('是哪個帳戶的明細').selectOption({ label: '現金回饋卡' });
  await expect(page.getByLabel('金額欄的正負')).toHaveValue('signed');
  await expect(page.getByText('+65', { exact: true })).toBeVisible();
});

const booked = (userId: string) => query("SELECT amount::float8 AS amount, original_amount::float8 AS original, currency, fx_rate::float8 AS rate, account_id FROM transactions WHERE user_id = $1 AND note = '利息'", [userId]);

test('台幣有小數：先說會記成多少，記好後差額和重新對帳的結果相同', async ({ authedPage: page, testUser }) => {
  const account = await seed(page, testUser.id);
  const file = `${HEAD}2026/11/03,全聯,185,\n2026/11/05,計程車,240,\n2026/11/07,早餐,65,\n2026/11/06,利息,,100.5\n`;
  await page.goto(`/finance/reconciliation?accountId=${account}`);
  await pick(page, file);
  await compare(page);
  await expect(page.getByRole('heading', { name: '帳上比銀行少 100.50 元' })).toBeVisible();
  await page.getByRole('button', { name: '補記這一筆：利息' }).click();
  const sheet = page.getByRole('dialog', { name: '補記一筆收入' });
  await expect(sheet.getByText('會記成 101，和銀行差 0.50')).toBeVisible();
  await sheet.getByRole('button', { name: '存好' }).click();
  await expect(page.getByRole('heading', { name: '帳上比銀行多 0.50 元' })).toBeVisible();
  await expect(page.getByText('帳上記的是 101，和銀行差 0.50')).toBeVisible();
  expect(await booked(testUser.id)).toMatchObject([{ amount: 101, currency: 'TWD' }]);

  await page.getByRole('button', { name: '歷次對帳' }).click();
  await pick(page, file);
  await page.getByLabel('是哪個帳戶的明細').selectOption(account);
  await compare(page);
  await expect(page.getByRole('heading', { name: '帳上比銀行多 0.50 元' })).toBeVisible();
});

test('外幣帳戶的明細沒寫幣別：自己選了才記，用外幣和匯率記', async ({ authedPage: page, testUser }) => {
  const { id: account } = await callApi<{ id: string }>(page, 'POST', '/api/accounts', { name: '美元', category: 'bank', initialBalance: 0, currency: 'USD' });
  await callApi(page, 'PUT', '/api/exchange-rates/USD', { rateToTwd: 32 });
  await page.goto(`/finance/reconciliation?accountId=${account}`);
  await pick(page, `${HEAD}2026/11/06,利息,,12.5\n`);
  await compare(page);
  await page.getByRole('button', { name: '補記這一筆：利息' }).click();
  const sheet = page.getByRole('dialog', { name: '補記一筆收入' });
  await sheet.getByRole('button', { name: '存好' }).click();
  await expect(sheet.getByText('先選這筆錢的幣別')).toBeVisible();
  expect(await booked(testUser.id)).toHaveLength(0);
  await sheet.getByLabel('這筆錢的幣別').selectOption('USD');
  await expect(sheet.getByLabel('匯率（1 USD = ? TWD）')).toHaveValue('32');
  await expect(sheet.getByLabel('帳戶')).toHaveValue(account);
  await sheet.getByRole('button', { name: '存好' }).click();
  await expect(page.getByText('帳上記的是 US$12.50')).toBeVisible();
  expect(await booked(testUser.id)).toEqual([{ amount: 400, original: 12.5, currency: 'USD', rate: 32, account_id: account }]);
});

test('以前補記過的，重新整理後再按一次也不會多一筆，後來改過的內容留著', async ({ authedPage: page, testUser }) => {
  const account = await seed(page, testUser.id);
  await page.goto(`/finance/reconciliation?accountId=${account}`);
  await pick(page, `${HEAD}2026/11/06,利息,,20\n`);
  await compare(page);
  const add = async () => {
    await page.getByRole('button', { name: '補記這一筆：利息' }).click();
    await page.getByRole('dialog', { name: '補記一筆收入' }).getByRole('button', { name: '存好' }).click();
  };
  await add();
  await expect(page.getByText('已補記')).toBeVisible();
  await query("UPDATE transactions SET amount = 25, original_amount = 25, twd_amount = 25 WHERE user_id = $1 AND note = '利息'", [testUser.id]);
  await page.reload();
  await page.getByRole('button', { name: '取消標示：利息' }).click();
  await add();
  await expect(page.getByText('這一筆之前已經補記過')).toBeVisible();
  await expect(page.getByText('帳上記的是 25，和銀行差 5')).toBeVisible();
  await expect(page.getByRole('button', { name: '復原' })).toHaveCount(0);
  expect(await booked(testUser.id)).toMatchObject([{ amount: 25 }]);
});

test('超過兩萬筆、送出時超過 10 MB：先說清楚，不送出', async ({ authedPage: page, testUser }) => {
  const account = await seed(page, testUser.id);
  let sent = 0;
  page.on('request', (request) => { if (request.url().endsWith('/api/reconciliation/import')) sent += 1; });
  await page.goto(`/finance/reconciliation?accountId=${account}`);
  await pick(page, `日期,金額\n${'2026/11/06,1\n'.repeat(20_001)}`);
  await expect(page.getByText('這份明細有 20,001 筆，一次最多比對 20,000 筆')).toBeVisible();
  await expect(page.getByRole('button', { name: '開始比對' })).toBeDisabled();
  // 「日」的 Big5 是兩個位元組，UTF-8 是三個。檔案 7 MB，送出時超過 10 MB。
  const row = Buffer.concat([Buffer.from('2026/11/06,1,'), Buffer.from('a4e9'.repeat(180), 'hex'), Buffer.from('\n')]);
  await page.locator('input[type=file]').first().setInputFiles({ name: '大.csv', mimeType: 'text/csv', buffer: Buffer.concat([Buffer.from('a4e9b4c12caaf7c3422cba4bad6e0a', 'hex'), ...Array<Buffer>(19_000).fill(row)]) });
  await expect(page.getByRole('heading', { name: '讀到 19,000 筆' }).or(page.getByRole('heading', { name: '讀到 19000 筆' }))).toBeVisible();
  await compare(page);
  await expect(page.getByText(/送出時有 10\.\d MB，一次最多 10 MB/)).toBeVisible();
  expect(sent).toBe(0);
});

test('檢視者看得到歷次結果，不能匯入也不能標示', async ({ authedPage: page, testUser }) => {
  const ledger = await createSharedLedger(page, '家用');
  const reply = await page.request.post('/api/reconciliation/import', {
    headers: { Origin: new URL(process.env.E2E_BASE_URL!).origin, 'x-ledger-id': ledger.id },
    data: { format: 'csv', filename: '家用.csv', content: '日期,金額\n2026-11-03,-185\n', profile: { columns: { date: '日期', amount: '金額' } } },
  });
  expect(reply.ok()).toBe(true);
  await query("UPDATE ledger_members SET role = 'viewer' WHERE ledger_id = $1 AND user_id = $2", [ledger.id, testUser.id]);
  await page.addInitScript((id) => localStorage.setItem('assetpilot.active-ledger-id', id), ledger.id);
  await page.goto('/finance/reconciliation');
  await expect(page.getByText('你在這本帳本只能查看')).toBeVisible();
  await expect(page.locator('input[type=file]')).toHaveCount(0);
  await page.getByRole('button', { name: /家用\.csv/ }).click();
  await expect(page.getByRole('heading', { name: '帳上比銀行多 185 元' })).toBeVisible();
  await expect(page.getByRole('button', { name: /補記這一筆|標示沒問題/ })).toHaveCount(0);
});

for (const theme of ['light', 'dark'] as const) {
  test(`對帳與匯出匯入頁沒有重大無障礙問題（${theme}）`, async ({ authedPage: page, testUser }, info) => {
    const account = await seed(page, testUser.id);
    await forceTheme(page, theme);
    await page.goto(`/finance/reconciliation?accountId=${account}`);
    await pick(page, `${HEAD}2026/11/03,全聯,185,\n2026/11/05,計程車,320,\n合計,,505,\n`);
    await page.getByRole('checkbox', { name: /略過這 1 列/ }).check();
    await page.getByText('檔案格式', { exact: true }).click();
    await assertNoSeriousA11yViolations(page, info, `reconcile-import-${theme}`);
    await compare(page);
    await expect(page.getByRole('heading', { name: /帳上比銀行/ })).toBeVisible();
    await assertNoSeriousA11yViolations(page, info, `reconcile-result-${theme}`);
    await page.goto('/settings/export');
    await page.waitForLoadState('networkidle');
    await pick(page, '日期,類型,金額\n2026-11-03,支出,5\n壞,支出,5\n');
    await expect(page.getByRole('heading', { name: '會新增 1 筆' })).toBeVisible();
    await assertNoSeriousA11yViolations(page, info, `transfer-${theme}`);
  });
}
