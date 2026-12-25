// tests/e2e/recurring.test.ts — 固定收支
import type { Page } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { callApi } from './support/api';
import { query } from './support/db';
import { test, expect } from './support/fixtures';
import { createE2EExpenseCategory } from './support/testUser';
import { forceTheme } from './support/theme';

// 伺服器用真正的時間補記，日期都用今天往後推，才不會被自動入帳。
const later = (days: number) => new Date(Date.now() + 8 * 3_600_000 + days * 86_400_000).toISOString().slice(0, 10);
interface Rule { id: string; note: string; amount: number; currency: string; fxFee: number; isActive: boolean; excludeFromStats: boolean; categoryId: string | null }
const rules = (page: Page) => callApi<Rule[]>(page, 'GET', '/api/recurring');
const add = (page: Page, rule: object) => callApi<{ id: string }>(page, 'POST', '/api/recurring', { type: 'expense', amount: 100, currency: 'TWD', fxRate: 1, categoryId: null, accountId: null, frequency: 'monthly', startDate: later(30), note: '', ...rule });
const row = (page: Page, name: string) => page.getByRole('main').getByRole('listitem').filter({ hasText: name });

test('新增時看得到接下來三次的日期，存好、修改、刪除都對', async ({ authedPage: page }) => {
  await page.clock.setFixedTime(new Date('2026-12-15T04:00:00Z'));
  await page.goto('/finance/recurring');
  await page.getByRole('button', { name: '新增固定收支' }).click();
  const dialog = page.getByRole('dialog'), preview = dialog.locator('[data-recurring-preview]');
  await dialog.getByRole('textbox', { name: '金額' }).fill('1,200');
  await dialog.getByLabel('起始日期').fill('2027-01-31');
  // 沒有 31 日的月份算在月底，之後回到 31 日，和伺服器相同。
  await expect(preview.getByRole('listitem')).toHaveText([/^1 月 31 日/, /^2 月 28 日/, /^3 月 31 日/]);
  await dialog.getByLabel('起始日期').fill('2026-10-05');
  await expect(preview).toContainText('已經過了 3 期');
  await dialog.getByLabel('起始日期').fill('2036-01-05');
  await dialog.getByLabel('名稱').fill('健身房');
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog).toBeHidden();
  await expect(row(page, '健身房')).toContainText('1,200');

  await row(page, '健身房').getByRole('button').click();
  await dialog.getByRole('button', { name: '編輯' }).click();
  await dialog.getByRole('switch', { name: '不計入統計' }).check();
  await dialog.getByRole('button', { name: '存好修改' }).click();
  await expect(row(page, '健身房')).toContainText('不計入統計');
  expect((await rules(page)).map((rule) => [rule.note, rule.amount, rule.excludeFromStats])).toEqual([['健身房', 1200, true]]);

  await row(page, '健身房').getByRole('button').click();
  await dialog.getByRole('button', { name: '刪除' }).click();
  const confirm = page.getByRole('dialog', { name: '刪除這筆固定收支？' });
  await expect(confirm).toContainText('已經記好的交易都會留著');
  await confirm.getByRole('button', { name: '刪除' }).click();
  await expect(page.getByText('還沒有固定收支')).toBeVisible();
  expect(await rules(page)).toEqual([]);
});

test('外幣：慢的匯率不蓋掉自己填的，手續費自動算也能自己改', async ({ authedPage: page }) => {
  await callApi(page, 'POST', '/api/accounts', { name: '出國卡', initialBalance: 0, currency: 'TWD', category: 'credit_card', overseasFeeRate: 1.5 });
  let release = () => {};
  const held = new Promise<void>((resolve) => { release = resolve; });
  await page.route('**/api/exchange-rates/refresh', async (route) => { await held; await route.fulfill({ json: { rates: [{ currency: 'USD', rateToTwd: 99 }] } }); });
  await page.goto('/finance/recurring');
  await page.getByRole('button', { name: '新增固定收支' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByRole('textbox', { name: '金額' }).fill('100');
  await dialog.getByLabel('從哪個帳戶付').selectOption({ label: '出國卡' });
  await dialog.getByLabel('幣別').selectOption('USD');
  await dialog.getByLabel(/^匯率/).fill('32');
  release();
  await expect(dialog.getByLabel('國外刷卡手續費')).toHaveValue('48');
  await page.waitForTimeout(300);
  await expect(dialog.getByLabel(/^匯率/)).toHaveValue('32');
  await dialog.getByLabel('國外刷卡手續費').fill('60');
  await dialog.getByRole('button', { name: '自動計算' }).click();
  await expect(dialog.getByLabel('國外刷卡手續費')).toHaveValue('48');
  await dialog.getByLabel('國外刷卡手續費').fill('60');
  await dialog.getByLabel('起始日期').fill(later(20));
  await dialog.getByLabel('名稱').fill('雲端硬碟');
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog).toBeHidden();
  expect((await rules(page)).map((rule) => [rule.amount, rule.currency, rule.fxFee])).toEqual([[3200, 'USD', 60]]);
});

test('編輯外幣：看到的是原本的外幣金額，存一次不會多乘一次匯率', async ({ authedPage: page }) => {
  const { id: accountId } = await callApi<{ id: string }>(page, 'POST', '/api/accounts', { name: '出國卡', initialBalance: 0, currency: 'TWD', category: 'credit_card', overseasFeeRate: 1.5 });
  await add(page, { amount: 9.99, currency: 'USD', fxRate: 31, fxFee: 60, accountId, note: '雲端硬碟' });
  await page.goto('/finance/recurring');
  const dialog = page.getByRole('dialog');
  await row(page, '雲端硬碟').getByRole('button').click();
  await dialog.getByRole('button', { name: '編輯' }).click();
  await expect(dialog.getByRole('textbox', { name: '金額' })).toHaveValue('9.99');
  await dialog.getByRole('button', { name: '存好修改' }).click();
  await expect(page.getByRole('dialog', { name: '編輯固定收支' })).toBeHidden();
  await expect(row(page, '雲端硬碟')).toContainText('9.99');
  expect((await rules(page)).map((rule) => [rule.amount, rule.originalAmount, rule.fxFee])).toEqual([[310, 9.99, 60]]);
});

test('停止記帳的排在最前面，換一個分類就會繼續；暫停的分開放，可以恢復', async ({ authedPage: page, testUser }) => {
  const category = await createE2EExpenseCategory(testUser.id, '訂閱');
  await add(page, { note: '房租', startDate: later(3) });
  const broken = await add(page, { note: '健身房', startDate: later(9) }), paused = await add(page, { note: '影音', startDate: later(12) });
  await query("UPDATE recurring SET needs_attention = 1, category_id = 'gone' WHERE id = $1", [broken.id]);
  await callApi(page, 'PATCH', `/api/recurring/${paused.id}/toggle`);

  await page.goto('/finance/recurring');
  await expect(page.locator('[data-recurring] section, [data-recurring] [aria-labelledby]').first()).toContainText('1 筆沒有自動記帳');
  await expect(row(page, '房租')).toContainText('3 天後');
  await page.getByRole('button', { name: '去修正：健身房' }).click();
  const dialog = page.getByRole('dialog');
  await expect(dialog).toContainText('原本的分類刪掉了');
  await dialog.getByRole('button', { name: '存好修改' }).click();
  await expect(dialog.getByRole('alert')).toContainText('選一個分類');
  await dialog.getByLabel('分類').selectOption({ label: '訂閱' });
  await dialog.getByRole('button', { name: '存好修改' }).click();
  await expect(page.locator('[data-recurring-trouble]')).toHaveCount(0);
  expect((await rules(page)).find((rule) => rule.id === broken.id)?.categoryId).toBe(category);

  // 第一次的回應斷掉，再按一次不會又切回暫停。
  let cut = true;
  await page.route('**/toggle', async (route) => { if (!cut) return route.fallback(); cut = false; await route.fetch(); await route.abort(); });
  await page.getByRole('button', { name: '恢復：影音' }).click();
  await expect(page.getByRole('main').getByRole('alert')).toContainText('不確定');
  await page.getByRole('button', { name: '恢復：影音' }).click();
  await expect(page.getByText('已恢復「影音」')).toBeVisible();
  expect((await rules(page)).find((rule) => rule.id === paused.id)?.isActive).toBe(true);
});

test('沒收到回應時重試，不會多出一筆；檢視者不能修改', async ({ authedPage: page }) => {
  await page.goto('/finance/recurring');
  await page.getByRole('button', { name: '新增固定收支' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByRole('textbox', { name: '金額' }).fill('390');
  await dialog.getByLabel('起始日期').fill(later(5));
  await dialog.getByLabel('名稱').fill('影音');
  let cut = true;
  await page.route('**/api/recurring', async (route) => {
    if (route.request().method() !== 'POST' || !cut) return route.fallback();
    cut = false;
    await route.fetch();
    await route.abort();
  });
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog.getByRole('alert')).toContainText('不確定有沒有存好');
  await dialog.getByRole('button', { name: '再試一次' }).click();
  await expect(dialog).toBeHidden();
  expect(await rules(page)).toHaveLength(1);

  await page.route('**/api/ledgers', async (route) => {
    const response = await route.fetch();
    await route.fulfill({ response, json: (await response.json()).map((ledger: object) => ({ ...ledger, role: 'viewer' })) });
  });
  await page.reload();
  await row(page, '影音').getByRole('button').click();
  await expect(dialog).toContainText('接下來三次');
  await expect(page.getByRole('button', { name: '新增固定收支' })).toHaveCount(0);
  for (const name of ['編輯', '暫停', '刪除']) await expect(dialog.getByRole('button', { name, exact: true })).toHaveCount(0);
  await page.unrouteAll({ behavior: 'ignoreErrors' });
});

test('系統建議：帶入原幣金額與當時的匯率，存好後不再出現', async ({ authedPage: page }) => {
  let suggestions: object[] = [{ signature: 's1', type: 'expense', amount: 320, suggestedAmount: 10, currency: 'USD', fxRate: '32', categoryId: null, accountId: null, frequency: 'monthly', suggestedStartDate: later(8), sampleNote: '雲端', occurrences: 4, lastDate: later(-22), confidence: 0.9 }];
  await page.route('**/api/recurring/suggestions', (route) => route.fulfill({ json: { enabled: true, suggestions } }));
  const dismissed: unknown[] = [], sent: any[] = [];
  await page.route('**/api/recurring/suggestions/dismiss', (route) => { dismissed.push(route.request().postDataJSON()); suggestions = []; return route.fulfill({ json: { success: true } }); });
  await page.route('**/api/recurring', (route) => {
    if (route.request().method() !== 'POST') return route.fallback();
    sent.push(route.request().postDataJSON());
    return route.fulfill({ json: { id: 'new' } });
  });
  await page.goto('/finance/recurring');
  await page.getByRole('button', { name: '設為固定收支：雲端' }).click();
  const dialog = page.getByRole('dialog');
  await expect(dialog.getByRole('textbox', { name: '金額' })).toHaveValue('10');
  await expect(dialog.getByLabel(/^匯率/)).toHaveValue('32');
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(page.getByText('可能是固定收支')).toHaveCount(0);
  expect(sent).toMatchObject([{ amount: 10, currency: 'USD', fxRate: 32, smartSuggestionSignature: 's1' }]);
  expect(dismissed).toEqual([{ signature: 's1' }]);
});

for (const theme of ['light', 'dark'] as const) {
  test(`清單、明細與表單沒有嚴重的無障礙問題（${theme}）`, async ({ authedPage: page }, testInfo) => {
    const broken = await add(page, { note: '健身房' }), paused = await add(page, { note: '影音' });
    await add(page, { note: '房租', startDate: later(3) });
    await query("UPDATE recurring SET needs_attention = 1, category_id = 'gone' WHERE id = $1", [broken.id]);
    await callApi(page, 'PATCH', `/api/recurring/${paused.id}/toggle`);
    await forceTheme(page, theme);
    await page.goto('/finance/recurring');
    await expect(row(page, '房租')).toBeVisible();
    await assertNoSeriousA11yViolations(page, testInfo, `recurring-${theme}`);
    await row(page, '房租').getByRole('button').click();
    await expect(page.getByRole('dialog')).toContainText('接下來三次');
    await page.waitForTimeout(400);
    await assertNoSeriousA11yViolations(page, testInfo, `recurring-sheet-${theme}`);
    await page.getByRole('dialog').getByRole('button', { name: '編輯' }).click();
    await expect(page.getByRole('dialog', { name: '編輯固定收支' })).toBeVisible();
    await page.waitForTimeout(400);
    await assertNoSeriousA11yViolations(page, testInfo, `recurring-form-${theme}`);
  });
}

test('別的地方剛改過：並排給使用者選；只是自動入帳就直接存', async ({ authedPage: page }) => {
  const rule = { type: 'expense', amount: 500, currency: 'TWD', fxRate: 1, categoryId: null, accountId: null, frequency: 'monthly', startDate: '2030-01-05', note: '電話費', excludeFromStats: false };
  const { id } = await callApi<{ id: string }>(page, 'POST', '/api/recurring', rule);
  const saved = async () => (await callApi<{ amount: number; note: string }[]>(page, 'GET', '/api/recurring'))[0];
  const compare = page.getByRole('dialog', { name: '這筆剛才在別的地方改過' });
  const edit = async (amount: string) => {
    await row(page, '電話費').getByRole('button').click();
    await page.getByRole('dialog').getByRole('button', { name: '編輯' }).click();
    await page.getByRole('dialog').getByRole('textbox', { name: '金額' }).fill(amount);
  };
  await page.goto('/finance/recurring');
  await edit('700');
  await callApi(page, 'PUT', `/api/recurring/${id}`, { ...rule, amount: 600, currency: 'USD', fxRate: 30 });
  await page.getByRole('button', { name: '存好修改' }).click();
  await expect(compare.getByRole('row', { name: /金額/ })).toContainText(/600.*700/);
  expect((await saved()).amount).toBe(18000);
  await compare.getByRole('button', { name: '存我改的' }).click();
  await expect(page.getByRole('dialog')).toHaveCount(0);
  expect((await saved()).amount).toBe(700);

  // 版本變了、內容沒有變，例如剛好自動入帳，不必問。
  await edit('800');
  await callApi(page, 'PUT', `/api/recurring/${id}`, { ...rule, amount: 700 });
  await page.getByRole('button', { name: '存好修改' }).click();
  await expect(page.getByRole('dialog')).toHaveCount(0);
  expect((await saved()).amount).toBe(800);
});
