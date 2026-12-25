// tests/e2e/transactions-batch.test.ts — 交易的多選與批次操作：畫面上看到的，就是實際改到的
import type { Page } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { query } from './support/db';
import { expect, test } from './support/fixtures';
import { createE2EExpenseCategory, createE2EIncomeCategory, createE2ETransaction } from './support/testUser';
import { addTransfer, ALL, LIST, panel, row } from './support/transactionList';

const batchBar = (page: Page) => page.getByRole('region', { name: '批次操作' });
const notesOf = async (userId: string) => (await query<{ note: string }>('SELECT note FROM transactions WHERE user_id = $1 ORDER BY note', [userId])).map(({ note }) => note);
const reread = (page: Page) => page.evaluate(() => window.dispatchEvent(new CustomEvent('assetpilot:data-changed', { detail: { scope: 'transactions' } })));

test('多選與選取全部把轉帳算一筆，改日期與刪除時兩邊都會改到', async ({ authedPage: page, baseURL, testUser }) => {
  for (let index = 0; index < 51; index += 1) await createE2ETransaction(testUser.id, { date: '2026-03-10', amount: 1, note: `其他 ${index}` });
  const { from, to } = await addTransfer(page, baseURL!, '搬錢');
  const dates = async () => (await query<{ date: string }>("SELECT date::text AS date FROM transactions WHERE user_id = $1 AND type LIKE 'transfer%'", [testUser.id])).map(({ date }) => date);
  const bar = page.getByRole('region', { name: '批次操作' });
  await page.goto(ALL);
  await page.locator('[data-tx]').first().getByRole('checkbox').check();
  await bar.getByRole('button', { name: '選取全部 52 筆' }).click();
  await expect(bar).toContainText('已選 52 筆');
  await expect(bar.getByRole('button', { name: /^選取全部/ })).toHaveCount(0);
  await bar.getByRole('button', { name: '取消選取' }).click();
  await expect(page.getByRole('region', { name: '交易清單' })).toBeFocused();

  await page.goto(`${LIST}?accountId=${to}`); // 只看得到轉入那一邊
  await row(page, '甲戶 → 乙戶').getByRole('checkbox').check();
  await bar.getByRole('button', { name: '日期' }).click();
  await page.getByLabel('新日期').fill('2026-02-20');
  await expect(page.getByRole('dialog')).toContainText('轉帳會連另一個帳戶那邊一起改日期');
  await page.getByRole('dialog').getByRole('button', { name: '改 1 筆' }).click();
  await expect(page.getByText('已改 1 筆')).toBeVisible();
  expect(await dates()).toEqual(['2026-02-20', '2026-02-20']);

  await page.goto(`${LIST}?accountId=${from}`);
  await row(page, '甲戶 → 乙戶').getByRole('checkbox').check();
  await bar.getByRole('button', { name: '刪除' }).click();
  const dialog = page.getByRole('dialog', { name: '刪除 1 筆交易？' });
  await expect(dialog).toContainText('轉帳會連轉出和轉入兩邊一起刪掉');
  await dialog.getByRole('button', { name: '刪除 1 筆' }).click();
  await expect(page.getByText('已刪除 1 筆')).toBeVisible();
  await expect(page.getByRole('region', { name: '沒有符合條件的交易' })).toBeFocused();
  expect(await dates()).toEqual([]);
});

test('確認刪除時別處剛改過金額：一筆都不刪，換成新的金額，再按才刪', async ({ authedPage: page, testUser }) => {
  const id = await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 10, note: '改過的' });
  await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 20, note: '沒改的' });
  await page.goto(ALL);
  await page.getByRole('checkbox', { name: '選取已載入的交易' }).check();
  await batchBar(page).getByRole('button', { name: '刪除' }).click();
  const dialog = page.getByRole('dialog', { name: '刪除 2 筆交易？' });
  await expect(dialog).toContainText('選取的 2 筆收支合計是 −30');
  await query('UPDATE transactions SET amount = 5000, original_amount = 5000, twd_amount = 5000, updated_at = updated_at + 1 WHERE id = $1', [id]);
  await dialog.getByRole('button', { name: '刪除 2 筆' }).click();
  await expect(dialog.getByRole('alert')).toContainText('這次沒有動到任何一筆');
  await expect(dialog).toContainText('選取的 2 筆收支合計是 −5,020');
  expect(await notesOf(testUser.id)).toHaveLength(2);
  await dialog.getByRole('button', { name: '刪除 2 筆' }).click();
  await expect(page.getByText('已刪除 2 筆')).toBeVisible();
  expect(await notesOf(testUser.id)).toEqual([]);
});

test('單筆刪除也一樣：別處剛改過就先不刪', async ({ authedPage: page, testUser }) => {
  const id = await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 10, note: '早餐' });
  await page.goto(`${ALL}&tx=${id}`);
  await panel(page).getByRole('button', { name: '刪除這筆' }).click();
  const dialog = page.getByRole('dialog', { name: '刪除這筆交易？' });
  await query('UPDATE transactions SET amount = 5000, original_amount = 5000, twd_amount = 5000, updated_at = updated_at + 1 WHERE id = $1', [id]);
  await dialog.getByRole('button', { name: '刪除', exact: true }).click();
  await expect(dialog.getByRole('alert')).toContainText('先沒有刪');
  await expect(dialog).toContainText('5,000');
  expect(await notesOf(testUser.id)).toEqual(['早餐']);
  await dialog.getByRole('button', { name: '刪除', exact: true }).click();
  await expect(page.getByText('已刪除「早餐」')).toBeVisible();
  expect(await notesOf(testUser.id)).toEqual([]);
});

test('「選取全部」還沒讀完就取消選取，結果回來也不會又選起來', async ({ authedPage: page, testUser }) => {
  for (let index = 0; index < 51; index += 1) await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 1, note: `其他 ${index}` });
  let release = () => {};
  const held = new Promise<void>((resolve) => { release = resolve; });
  await page.goto(ALL);
  await page.getByRole('checkbox', { name: '選取已載入的交易' }).check();
  await page.route((url) => url.pathname === '/api/transactions' && url.searchParams.get('limit') === '500', async (route) => { await held; await route.continue(); });
  await batchBar(page).getByRole('button', { name: '選取全部 51 筆' }).click();
  await batchBar(page).getByRole('button', { name: '取消選取' }).click();
  const answered = page.waitForResponse((response) => new URL(response.url()).searchParams.get('limit') === '500');
  release();
  await answered;
  await page.waitForTimeout(300);
  await expect(batchBar(page)).toHaveCount(0);
  await expect(page.locator('[data-tx][data-selected]')).toHaveCount(0);
});

test('選取裡有還沒載入到的，重讀後也會核對；改成不符合篩選的也移出', async ({ authedPage: page, testUser }) => {
  const last = await createE2ETransaction(testUser.id, { date: '2026-02-01', amount: 1, note: '最後一筆' });
  for (let index = 0; index < 51; index += 1) await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 1, note: `其他 ${index}` });
  await page.goto(`${LIST}?dateFrom=2026-02-01&dateTo=2026-02-28`);
  await page.getByRole('checkbox', { name: '選取已載入的交易' }).check();
  await batchBar(page).getByRole('button', { name: '選取全部 52 筆' }).click();
  await expect(batchBar(page)).toContainText('已選 52 筆');
  await query('DELETE FROM transactions WHERE id = $1', [last]);
  await reread(page);
  await expect(batchBar(page)).toContainText('已選 51 筆');
  await expect(page.getByText('有 1 筆已經不在清單裡，已從選取移除')).toBeVisible();
  await query("UPDATE transactions SET date = '2026-03-01', updated_at = updated_at + 1 WHERE user_id = $1 AND note IN ('其他 0', '其他 1')", [testUser.id]);
  await reread(page);
  await expect(batchBar(page)).toContainText('已選 49 筆');
});

test('確認視窗開著時按返回換了條件：視窗關閉、選取清空，不會送出', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 10, note: '早餐' });
  await createE2ETransaction(testUser.id, { type: 'income', date: '2026-02-10', amount: 20, note: '薪水' });
  await page.goto(ALL);
  await page.goto(`${LIST}?type=income&dateFrom=2026-02-01&dateTo=2026-02-28`);
  await page.getByRole('button', { name: '移除篩選：收入' }).click();
  await expect(page.locator('[data-tx]')).toHaveCount(2);
  await page.getByRole('checkbox', { name: '選取已載入的交易' }).check();
  await batchBar(page).getByRole('button', { name: '刪除' }).click();
  await expect(page.getByRole('dialog', { name: '刪除 2 筆交易？' })).toBeVisible();
  await page.goBack();
  await expect(page.getByRole('dialog')).toHaveCount(0);
  await expect(page.locator('[data-tx]')).toHaveCount(1);
  await expect(batchBar(page)).toHaveCount(0);
  await page.goForward();
  await expect(page.locator('[data-tx]')).toHaveCount(2);
  await expect(batchBar(page)).toHaveCount(0); // 換回來也要重新選
  expect(await notesOf(testUser.id)).toHaveLength(2);
});

test('手續費和原交易連動時，視窗寫的筆數就是實際刪掉的筆數', async ({ authedPage: page, testUser }) => {
  const [main, fee] = [await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 600, note: '國外訂閱' }), await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 9, note: '自動手續費' })];
  await query('UPDATE transactions SET linked_id = $2 WHERE id = $1', [main, fee]);
  await query('UPDATE transactions SET linked_id = $2, is_fx_fee = 1 WHERE id = $1', [fee, main]);
  await page.goto(ALL);
  await row(page, '國外訂閱').getByRole('checkbox').check();
  await batchBar(page).getByRole('button', { name: '日期' }).click();
  await expect(page.getByRole('dialog')).toContainText('國外刷卡手續費會跟著原本的交易一起改');
  await page.getByRole('dialog').getByRole('button', { name: '取消' }).click();
  await batchBar(page).getByRole('button', { name: '取消選取' }).click();
  await row(page, '自動手續費').getByRole('checkbox').check();
  await batchBar(page).getByRole('button', { name: '刪除' }).click();
  const dialog = page.getByRole('dialog', { name: '刪除 2 筆交易？' });
  await expect(dialog).toContainText('選取的 1 筆收支合計是 −9');
  await expect(dialog).toContainText('沒有選到但會一起刪掉的有 1 筆');
  await dialog.getByRole('button', { name: '刪除 2 筆' }).click();
  await expect(page.getByText('已刪除 2 筆')).toBeVisible();
  expect(await notesOf(testUser.id)).toEqual([]);
});

test('手機確認刪除時，選取的已經在別處刪掉：關掉視窗並說明，不會問要不要刪 0 筆', async ({ authedPage: page, testUser }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  const id = await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 10, note: '早餐' });
  await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 20, note: '午餐' });
  await page.goto(ALL);
  await page.getByRole('button', { name: '選取', exact: true }).click();
  await row(page, '早餐').getByRole('button').click();
  await batchBar(page).getByRole('button', { name: '刪除' }).click();
  await query('DELETE FROM transactions WHERE id = $1', [id]);
  await page.getByRole('dialog').getByRole('button', { name: '刪除 1 筆' }).click();
  await expect(page.getByText('有 1 筆已經不在清單裡，已從選取移除')).toBeVisible();
  await expect(page.getByRole('dialog')).toHaveCount(0);
  await expect(batchBar(page).getByRole('button', { name: '刪除' })).toBeDisabled();
  expect(await notesOf(testUser.id)).toEqual(['午餐']);
});

test('批次改分類：先說明會改幾筆、略過哪些；換篩選就清掉選取', async ({ authedPage: page, testUser }, testInfo) => {
  const to = await createE2EExpenseCategory(testUser.id, '批次日用', await createE2EExpenseCategory(testUser.id, '批次購物'));
  const salary = await createE2EIncomeCategory(testUser.id, '批次薪資', await createE2EIncomeCategory(testUser.id, '批次收入'));
  await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 10, note: '肥皂' });
  await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 20, note: '毛巾' });
  await createE2ETransaction(testUser.id, { type: 'income', date: '2026-02-10', amount: 900, note: '薪水', categoryId: salary });
  await createE2ETransaction(testUser.id, { type: 'transfer_out', date: '2026-02-10', amount: 40, note: '提款' });
  await page.goto(ALL);
  await page.getByRole('checkbox', { name: '選取已載入的交易' }).check();
  const bar = page.getByRole('region', { name: '批次操作' });
  await expect(bar).toContainText('已選 4 筆');
  await expect(bar).toContainText('+870');
  await bar.getByRole('button', { name: '分類' }).click();
  const dialog = page.getByRole('dialog', { name: '改 4 筆的分類' });
  await dialog.getByRole('button', { name: '批次日用' }).click();
  await expect(dialog).toContainText('略過 1 筆轉帳');
  await expect(dialog).toContainText('略過 1 筆收入');
  await expect(dialog.getByRole('listitem').filter({ hasText: '肥皂' })).toContainText('批次日用');
  await assertNoSeriousA11yViolations(page, testInfo, 'transaction-batch');
  await dialog.getByRole('button', { name: '改 2 筆' }).click();
  await expect(page.getByText('已改 2 筆，略過 2 筆')).toBeVisible();
  const saved = await query<{ note: string; category_id: string | null }>('SELECT note, category_id FROM transactions WHERE user_id = $1', [testUser.id]);
  expect(Object.fromEntries(saved.map((item) => [item.note, item.category_id || '']))).toEqual({ 肥皂: to, 毛巾: to, 薪水: salary, 提款: '' });

  await row(page, '肥皂').getByRole('checkbox').check();
  await expect(bar).toContainText('已選 1 筆');
  await page.getByRole('searchbox', { name: '店名、備註、金額' }).fill('毛巾');
  await expect(row(page, '肥皂')).toHaveCount(0);
  await expect(bar).toHaveCount(0);
});

test('手機用「選取」進入多選，批次刪除說明筆數與金額', async ({ authedPage: page, testUser }, testInfo) => {
  await page.setViewportSize({ width: 390, height: 844 });
  for (const [index, note] of ['甲', '乙', '丙'].entries()) await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 10 * (index + 1), note: `刪除測試${note}` });
  await page.goto(ALL);
  await page.getByRole('button', { name: '選取', exact: true }).click();
  await row(page, '刪除測試甲').getByRole('button').click();
  await row(page, '刪除測試丙').getByRole('button').click();
  await assertNoSeriousA11yViolations(page, testInfo, 'transaction-selecting');
  await page.getByRole('region', { name: '批次操作' }).getByRole('button', { name: '刪除' }).click();
  const dialog = page.getByRole('dialog', { name: '刪除 2 筆交易？' });
  await expect(dialog).toContainText('−40');
  await dialog.getByRole('button', { name: '刪除 2 筆' }).click();
  await expect(page.getByText('已刪除 2 筆')).toBeVisible();
  await expect(page.locator('[data-tx]')).toHaveCount(1);
});

test('刪除其實成功、只是沒收到回應：清單會重讀，不會一直留著已經刪掉的交易', async ({ authedPage: page, testUser }) => {
  for (const note of ['單筆', '整批甲', '整批乙', '留下']) await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 10, note });
  // 伺服器收到也做完了，但回應在路上變成 504。
  await page.route('**/api/transactions/batch-delete', async (route) => {
    await route.fetch();
    await route.fulfill({ status: 504, body: '' });
  });
  await page.goto(ALL);
  await row(page, '單筆').click();
  await panel(page).getByRole('button', { name: '刪除' }).click();
  await page.getByRole('dialog', { name: '刪除這筆交易？' }).getByRole('button', { name: '刪除', exact: true }).click();
  await expect(row(page, '單筆')).toHaveCount(0);
  expect(await notesOf(testUser.id)).not.toContain('單筆');

  await page.goto(ALL);
  for (const note of ['整批甲', '整批乙']) await row(page, note).getByRole('checkbox').check();
  await batchBar(page).getByRole('button', { name: '刪除' }).click();
  await page.getByRole('dialog', { name: '刪除 2 筆交易？' }).getByRole('button', { name: '刪除 2 筆' }).click();
  await expect(row(page, '整批甲')).toHaveCount(0);
  await expect(row(page, '留下')).toBeVisible();
  expect(await notesOf(testUser.id)).toEqual(['留下']);
});
