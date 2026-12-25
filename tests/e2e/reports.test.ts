// tests/e2e/reports.test.ts — 報表（issue #264 / #255）
import { readFile } from 'node:fs/promises';
import type { Page } from '@playwright/test';
import { test, expect } from './support/fixtures';
import { createE2EExpenseCategory, createE2ETransaction } from './support/testUser';

function todayIsoDate(): string {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}

const total = (page: Page) => page.getByTestId('report-total');
/** 選「自訂」，再填起訖日。 */
async function pickDates(page: Page, from: string, to = from) {
  await page.getByRole('radiogroup', { name: '期間' }).getByText('自訂').click();
  await page.getByLabel('從哪一天').fill(from);
  await page.getByLabel('到哪一天').fill(to);
  await expect(page).toHaveURL((url) => url.searchParams.get('from') === from && url.searchParams.get('to') === to);
}

test('reports page summarizes seeded transactions for the current month', async ({ authedPage, testUser }) => {
  const seedDate = todayIsoDate();
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 3000, date: seedDate, note: 'E2E 報表測試' });

  await authedPage.goto('/finance/reports');
  await expect(authedPage.getByRole('heading', { name: '分析', level: 1 })).toBeVisible();
  await pickDates(authedPage, seedDate);

  await expect(authedPage.getByRole('heading', { name: /花了$/ })).toBeVisible();
  await expect(total(authedPage)).toHaveText('NT$3,000');
});

test('reports page converts to the selected base currency and exports matching CSV', async ({ authedPage, testUser }) => {
  const seedDate = todayIsoDate();
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 3000, date: seedDate, note: 'E2E 多幣別報表測試' });

  await authedPage.goto('/finance/reports');
  await pickDates(authedPage, seedDate);
  await authedPage.getByRole('button', { name: '報表選項' }).click();
  await authedPage.getByLabel('基準幣別').selectOption('USD');

  await expect(total(authedPage)).toHaveText('US$95.24');
  await expect(authedPage.getByRole('main').getByText(/全球即時匯率 API|系統預設匯率/)).toBeVisible();

  const downloadPromise = authedPage.waitForEvent('download');
  await authedPage.getByRole('button', { name: '匯出 CSV' }).click();
  const download = await downloadPromise;
  const csv = await readFile(await download.path(), 'utf8');
  expect(csv).toContain('幣別');
  expect(csv).toContain('USD');
  expect(csv).toContain('95.24');
  expect(csv).toContain('匯率來源');
  expect(csv).toContain('匯率時間');
});

test('report drill-down matches uncategorized and direct parent totals', async ({ authedPage: page, testUser }) => {
  const date = todayIsoDate();
  const parentId = await createE2EExpenseCategory(testUser.id, '報表父分類');
  const childId = await createE2EExpenseCategory(testUser.id, '報表子分類', parentId);

  await createE2ETransaction(testUser.id, { date, amount: 100, note: '篩選未分類交易' });
  await createE2ETransaction(testUser.id, { date, amount: 200, note: '篩選父分類交易', categoryId: parentId });
  await createE2ETransaction(testUser.id, { date, amount: 300, note: '篩選子分類交易', categoryId: childId });
  await createE2ETransaction(testUser.id, { date, amount: 400, note: '篩選統計以外交易', categoryId: parentId, excludeFromStats: true });

  const report = `/finance/reports?period=custom&from=${date}&to=${date}`;
  const transactions = page.getByRole('table');
  await page.goto(report);
  const categories = page.getByRole('region', { name: '花在哪裡' });
  // 只有一種紀錄的分類直接連到交易；有子分類的先展開。
  await categories.getByRole('link', { name: /^未分類/ }).click();
  await expect(transactions.getByText('篩選未分類交易', { exact: true })).toBeVisible();
  await expect(transactions.getByText('篩選父分類交易', { exact: true })).toBeHidden();

  await page.goto(report);
  await categories.getByRole('button', { name: /^報表父分類/ }).click();
  await expect(categories.getByRole('link', { name: /^報表子分類/ })).toContainText('300');
  await expect(categories.getByRole('link', { name: '看報表父分類的全部交易' })).toBeVisible();
  await categories.getByRole('link', { name: /^只記在報表父分類的/ }).click();
  await expect(transactions.getByText('篩選父分類交易', { exact: true })).toBeVisible();
  await expect(transactions.getByText('篩選子分類交易', { exact: true })).toBeHidden();
  await expect(transactions.getByText('篩選統計以外交易', { exact: true })).toBeHidden();
  await page.getByRole('button', { name: '更多篩選' }).click();
  await page.getByRole('switch', { name: '只看計入統計的' }).uncheck();
  await page.getByRole('button', { name: '套用' }).click();
  await expect(transactions.getByText('篩選統計以外交易', { exact: true })).toBeVisible();
  await expect(transactions.getByText('篩選子分類交易', { exact: true })).toBeHidden();

  await page.goto(`/finance/transactions?categoryId=${parentId}`);
  await expect(transactions.getByText('篩選父分類交易', { exact: true })).toBeVisible();
  await expect(transactions.getByText('篩選子分類交易', { exact: true })).toBeVisible();
  await expect(transactions.getByText('篩選統計以外交易', { exact: true })).toBeVisible();
});

test('heatmap opens zero-value records with the keyboard and excludes uncounted transactions', async ({ authedPage: page, testUser }) => {
  const date = `${new Date().getUTCFullYear() - 1}-01-01`;
  await createE2ETransaction(testUser.id, { date, amount: 0, note: '零元紀錄' });
  await createE2ETransaction(testUser.id, { date, amount: 10, note: '排除的紀錄', excludeFromStats: true });
  await page.goto('/finance/reports?tab=heatmap');
  await page.getByLabel('顯示範圍').selectOption(date.slice(0, 4));
  const card = page.getByRole('region', { name: '每天花多少' });
  await expect(card).toContainText('1 天有花錢');
  const chart = card.getByRole('slider');
  await chart.press('Home');
  await expect(chart).toHaveAttribute('aria-valuetext', /1\/1 週.，0$/);
  const nextDay = date.slice(0, -2) + '02';
  await card.locator(`rect[data-date="${nextDay}"]`).hover();
  await expect(chart).toHaveAttribute('aria-valuetext', /沒有花錢$/);
  await card.locator(`rect[data-date="${date}"]`).hover();
  await expect(chart).toHaveAttribute('aria-valuetext', /，0$/);
  await chart.press('Home');
  await chart.press('Enter');
  await expect(page).toHaveURL(/\/finance\/transactions\?/);
  expect(Object.fromEntries(new URL(page.url()).searchParams)).toMatchObject({
    type: 'expense', dateFrom: date, dateTo: date, includedInStats: '1',
  });
  await expect(page.getByRole('table').getByText('零元紀錄')).toBeVisible();
  await expect(page.getByRole('table').getByText('排除的紀錄')).toBeHidden();
});

test.describe('touch heatmap', () => {
  test.use({ hasTouch: true, viewport: { width: 390, height: 844 } });
  test('previews income before opening the tapped day', async ({ authedPage: page, testUser }) => {
    const date = new Date(Date.now() - 86400000).toISOString().slice(0, 10);
    await createE2ETransaction(testUser.id, { date, type: 'income', amount: 4321 });
    await page.goto('/finance/reports?tab=heatmap');
    const card = page.getByRole('region', { name: '每天收入多少' });
    const day = card.locator(`rect[data-date="${date}"]`);
    await card.scrollIntoViewIfNeeded();
    await expect(day).toBeInViewport();
    await day.tap();
    await expect(card.locator('[aria-live]')).toContainText('4,321');
    await expect(card.getByRole('link', { name: '看這天' })).toBeVisible();
    await expect(page).toHaveURL(/tab=heatmap/);
    await day.tap();
    await expect(page).toHaveURL(/\/finance\/transactions\?/);
    expect(Object.fromEntries(new URL(page.url()).searchParams)).toMatchObject({
      type: 'income', dateFrom: date, dateTo: date, includedInStats: '1',
    });
  });
});

// ── 改版後的規則 ──

const NOW = new Date('2026-12-24T04:00:00Z');

test('一句話講出和上個月差多少、主要是哪一類；支出變多不會寫成好事', async ({ authedPage: page, testUser }) => {
  const home = await createE2EExpenseCategory(testUser.id, '測試居住'), food = await createE2EExpenseCategory(testUser.id, '測試餐飲'), trip = await createE2EExpenseCategory(testUser.id, '測試旅遊');
  const rent = await createE2EExpenseCategory(testUser.id, '測試房租', home);
  for (const [date, amount, categoryId] of [['2026-10-05', 5000, rent], ['2026-10-06', 700, food], ['2026-09-05', 2500, rent], ['2026-09-06', 500, home], ['2026-09-07', 900, food], ['2026-09-20', 400, trip]] as const) {
    await createE2ETransaction(testUser.id, { date, amount, categoryId });
  }
  await page.goto('/finance/reports?period=custom&from=2026-10-01&to=2026-10-31');
  await expect(total(page)).toHaveText('NT$5,700');
  await expect(page.getByTestId('report-conclusion')).toHaveText('比 9 月多花 1,400，主要是測試居住');
  await expect(page.getByText('用 10/1–10/31 和 9/1–9/30 比')).toBeVisible();
  const moves = page.getByTestId('report-moves');
  await expect(moves.getByRole('listitem').filter({ hasText: '測試居住' })).toContainText('多 2,000');
  await expect(moves.getByRole('listitem').filter({ hasText: '測試餐飲' })).toContainText('少 200');
  await expect(moves.getByRole('listitem').filter({ hasText: '測試旅遊' })).toContainText('少 400');

  // 隱藏金額時，畫面、報讀文字、表格都不能露出來。
  await page.getByRole('button', { name: /隱藏金額/ }).click();
  await expect(total(page)).not.toContainText('5,700');
  await page.getByRole('button', { name: '看表格' }).first().click();
  const text = await page.locator('main').evaluate((main) => [main.textContent, ...[...main.querySelectorAll('[aria-label], [aria-valuetext], [title]')].flatMap((el) => [el.getAttribute('aria-label'), el.getAttribute('aria-valuetext'), el.getAttribute('title')])].join(' '));
  for (const secret of ['5,700', '1,400', '2,000', '5,000', '4,300']) expect(text).not.toContain(secret);
});

test('本月只和上個月的同一段日期比；今天以後先記好的算進合計，但不拿來比', async ({ authedPage: page, testUser }) => {
  // 用臺北的今天算，伺服器也是。上個月 1 日一定在同期裡，上個月最後一天只有月底才在。
  const today = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Taipei' }).format(new Date()), [year, month] = today.split('-').map(Number);
  const iso = (y: number, m: number, d: number) => new Date(Date.UTC(y, m - 1, d)).toISOString().slice(0, 10);
  const end = iso(year, month + 1, 0);
  await createE2ETransaction(testUser.id, { date: today, amount: 900 });
  await createE2ETransaction(testUser.id, { date: iso(year, month - 1, 1), amount: 300 });
  if (end > today) await createE2ETransaction(testUser.id, { date: end, amount: 5000 });
  await page.goto(`/finance/reports?period=custom&from=${iso(year, month, 1)}&to=${end}`);
  await expect(total(page)).toHaveText(end > today ? 'NT$5,900' : 'NT$900');
  await expect(page.getByTestId('report-conclusion')).toHaveText(/^比(上月同期|上個月)多花 600，主要是未分類$/);
  await page.getByRole('radiogroup', { name: '期間' }).getByText('近 3 個月').click();
  await expect(total(page)).toHaveText(end > today ? 'NT$6,200' : 'NT$1,200'); // 合計和首頁一樣算到月底
  await expect(page.getByTestId('report-conclusion')).toHaveText('前一段期間沒有紀錄，還不能比較');
});

test('舊網址照樣有效；翻到前後一段、換收支都記在網址上，記好一筆後原地更新', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { date: '2026-10-10', amount: 420 });
  await createE2ETransaction(testUser.id, { date: '2026-11-10', amount: 310 });
  await page.clock.setFixedTime(NOW);
  await page.goto('/finance/reports?tab=trend&period=last3&type=expense');
  await expect(total(page)).toHaveText('NT$730');
  await expect(page.getByRole('heading', { name: '每月花多少' })).toBeVisible();

  await page.goto('/finance/reports?period=lastMonth');
  await expect(total(page)).toHaveText('NT$310');
  await page.getByRole('button', { name: '看前一段期間' }).click();
  await expect(total(page)).toHaveText('NT$420');
  await expect(page).toHaveURL((url) => url.searchParams.get('period') === 'custom' && url.searchParams.get('from') === '2026-10-01' && url.searchParams.get('to') === '2026-10-31');

  await createE2ETransaction(testUser.id, { date: '2026-10-11', amount: 80 });
  await page.evaluate(() => window.dispatchEvent(new Event('assetpilot:data-changed')));
  await expect(total(page)).toHaveText('NT$500');
  await expect(page).toHaveURL(/from=2026-10-01/);

  await page.getByText('收入', { exact: true }).first().click();
  await expect(page).toHaveURL(/type=income/);
  await expect(page.getByText('這段期間沒有收入').first()).toBeVisible();
  await page.reload();
  await expect(page.getByRole('radio', { name: '收入' })).toBeChecked();
});

test('更新失敗時留著剛才的數字並說明；換條件才讀不到就不留舊的', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { date: todayIsoDate(), amount: 640 });
  await page.goto('/finance/reports');
  await expect(total(page)).toHaveText('NT$640');
  await page.route('**/api/reports?**', (route) => route.fulfill({ status: 503, json: {} }));
  await page.evaluate(() => window.dispatchEvent(new Event('assetpilot:data-changed')));
  await expect(page.getByText(/^暫時讀不到最新的資料/)).toBeVisible();
  await expect(total(page)).toHaveText('NT$640');
  await page.getByText('上月', { exact: true }).click();
  await expect(page.getByRole('main').getByRole('alert')).toContainText('暫時無法載入');
  await expect(total(page)).toHaveCount(0);
});

test('缺匯率時說明原因，可以改回台幣', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { date: todayIsoDate(), amount: 640 });
  await page.route(/\/api\/reports\?.*baseCurrency=THB/, (route) => route.fulfill({ status: 400, json: { error: '無法取得 THB 匯率，請先於匯率設定新增', code: 'RateUnavailable', baseCurrency: 'THB' } }));
  await page.goto('/finance/reports?baseCurrency=THB');
  await expect(page.getByText('還沒有 THB 的匯率')).toBeVisible();
  await expect(page.getByRole('link', { name: '去設定匯率' })).toHaveAttribute('href', '/finance/accounts');
  await page.getByRole('button', { name: '用台幣看' }).click();
  await expect(total(page)).toHaveText('NT$640');
  await expect(page).not.toHaveURL(/baseCurrency/);
});
