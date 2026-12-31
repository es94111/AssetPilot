// tests/e2e/transactions.test.ts — 新增交易（issue #264）、儲存後維持分頁位置
// 以 tests/e2e/support/fixtures.ts 的 authedPage 注入可重現的已登入測試使用者。
import type { Locator, Page } from '@playwright/test';
import { test, expect } from './support/fixtures';
import { importInvoice } from './support/api';
import { query } from './support/db';
import { createE2EExpenseCategory, createE2ETransaction } from './support/testUser';
import { pickAnyCategory, pickCategory, pickType, saveButton } from './support/transactionForm';

type CategoryItem = { id: string; name: string; type: string; parentId?: string | null };

// 列表依日期新到舊排序；每筆給不同日期，讓各頁內容可預期。
function seedDate(offset: number) {
  return new Date(Date.UTC(2026, 0, 1 + offset)).toISOString().slice(0, 10);
}

async function seedExpenses(
  userId: string,
  count: number,
  options: { categoryId: string; notes?: Record<number, string> },
) {
  for (let i = 0; i < count; i += 1) {
    await createE2ETransaction(userId, {
      type: 'expense',
      amount: 100 + i,
      date: seedDate(i),
      note: options.notes?.[i] ?? `E2E page seed ${i}`,
      categoryId: options.categoryId,
    });
  }
}

/** 取兩個不同父分類底下的支出子分類；toLabel 是明細面板寫的「父 › 子」。 */
async function pickExpenseLeafCategories(page: Page) {
  const response = await page.request.get('/api/categories');
  expect(response.ok()).toBeTruthy();
  const categories: CategoryItem[] = await response.json();
  const leaves = categories.filter((item) => item.type === 'expense' && item.parentId);
  const from = leaves[0];
  const to = leaves.find((item) => item.parentId !== from?.parentId);
  if (!from || !to) throw new Error('the test user needs expense leaf categories under two parents');
  const parentName = categories.find((item) => item.id === to.parentId)?.name;
  return { from, to, toLabel: `${parentName} › ${to.name}` };
}

async function chooseCategoryAndSave(page: Page, category: CategoryItem) {
  const dialog = page.getByRole('dialog');
  await pickCategory(dialog, category);
  await saveButton(dialog).click();
  await expect(dialog).toBeHidden();
}

const panel = (page: Page) => page.getByRole('complementary', { name: '交易明細' });
const rows = (page: Page) => page.locator('[data-tx]');

/** 按一列打開明細，再從明細進入編輯。 */
async function recategorizeRow(page: Page, row: Locator, category: CategoryItem) {
  await row.click();
  await panel(page).getByRole('button', { name: '編輯這筆' }).click();
  await chooseCategoryAndSave(page, category);
}

/** 每次 50 筆，按「載入更多」讀後面的。 */
async function loadMore(page: Page, expected: number) {
  await expect(rows(page)).toHaveCount(50);
  await page.getByRole('button', { name: '載入更多' }).click();
  await expect(rows(page)).toHaveCount(expected);
}

async function expectListQuery(page: Page, expected: Record<string, string>) {
  await expect(page).toHaveURL((url) => Object.entries(expected).every(([key, value]) => url.searchParams.get(key) === value));
}

test('transactions page loads', async ({ authedPage }) => {
  await authedPage.goto('/finance/transactions');
  await expect(authedPage.getByRole('heading', { name: '交易', level: 1 })).toBeVisible();
});

test('transactions and the dashboard show the same converted and original amounts', async ({ authedPage, testUser }) => {
  await createE2ETransaction(testUser.id, {
    amount: 405, currency: 'USD', originalAmount: 12.5, date: '2026-10-15', note: '合成外幣支出',
  });
  await createE2ETransaction(testUser.id, {
    amount: 217, currency: 'USD', date: '2026-10-16', note: '缺原幣金額的舊交易',
  });
  await authedPage.setViewportSize({ width: 390, height: 844 });
  for (const path of ['/dashboard?month=2026-10', '/finance/transactions?period=all']) {
    await authedPage.goto(path);
    const entry = authedPage.getByRole('listitem').filter({ hasText: '合成外幣支出' });
    await expect(entry).toContainText('−405');
    await expect(entry).toContainText('−US$12.50');
    const legacy = authedPage.getByRole('listitem').filter({ hasText: '缺原幣金額的舊交易' });
    await expect(legacy).toContainText('−217');
    await expect(legacy).not.toContainText(/US/);
  }
});

test('user gets an explicit category suggestion from matching transaction history', async ({ authedPage }) => {
  const categoriesResponse = await authedPage.request.get('/api/categories');
  expect(categoriesResponse.ok()).toBeTruthy();
  const categories = await categoriesResponse.json();
  const category = categories.find((item: { type: string; parentId?: string; id: string; name: string }) => item.type === 'expense' && item.parentId);
  expect(category, 'the test user has a default expense leaf category').toBeTruthy();
  const origin = new URL(categoriesResponse.url()).origin;

  for (const daysAgo of [21, 14, 7]) {
    const date = new Date(Date.now() - daysAgo * 86400_000).toISOString().slice(0, 10);
    const response = await authedPage.request.post('/api/transactions', {
      headers: { Origin: origin },
      data: {
        type: 'expense', amount: 420, date, categoryId: category.id,
        note: 'coffee shop', currency: 'TWD',
      },
    });
    expect(response.ok(), `transaction seed failed (${response.status()}): ${await response.text()}`).toBeTruthy();
  }

  await authedPage.goto('/finance/transactions');
  await authedPage.getByRole('button', { name: '記一筆' }).first().click();
  const dialog = authedPage.getByRole('dialog');
  await dialog.locator('#transaction-note').fill('coffee shop');

  // The recommendation is a button whose tooltip has the confidence percentage; it is not
  // applied until the user explicitly selects the suggestion.
  const suggestion = dialog.getByRole('button').filter({ hasText: category.name }).and(dialog.getByTitle(/\d+%/));
  await expect(suggestion).toBeVisible();
  await expect(dialog.locator('#transaction-category')).toHaveAttribute('data-value', '');
  await suggestion.click();
  await expect(dialog.locator('#transaction-category')).toHaveAttribute('data-value', category.id);
});

test('editing a transaction keeps the loaded rows and the position after saving', async ({ authedPage: page, testUser }) => {
  const { from, to, toLabel } = await pickExpenseLeafCategories(page);
  // 60 筆、每次 50 筆：第 3 舊的目標交易在第二批。
  await seedExpenses(testUser.id, 60, { categoryId: from.id, notes: { 2: 'E2E edit target' } });

  await page.goto('/finance/transactions?type=expense');
  await loadMore(page, 60);
  const target = page.getByRole('row').filter({ hasText: 'E2E edit target' });
  await target.scrollIntoViewIfNeeded();
  const scroll = await page.evaluate(() => window.scrollY);
  expect(scroll).toBeGreaterThan(1000);
  await recategorizeRow(page, target, to);

  await expect(target).toContainText(to.name);
  await expect(panel(page)).toContainText(toLabel);
  await expect(rows(page)).toHaveCount(60);
  expect(Math.abs(await page.evaluate(() => window.scrollY) - scroll)).toBeLessThan(120);
  await expectListQuery(page, { type: 'expense' });
});

async function expectAddKeepsRowsAndFilters(page: Page, userId: string, openAddDialog: (page: Page) => Promise<void>) {
  const { from } = await pickExpenseLeafCategories(page);
  await seedExpenses(userId, 60, { categoryId: from.id });

  await page.goto(`/finance/transactions?categoryId=${from.id}`);
  await expect(page.getByText('共 60 筆', { exact: true })).toBeVisible();
  await loadMore(page, 60);

  await openAddDialog(page);
  await page.getByRole('dialog').locator('#transaction-amount').fill('321');
  await chooseCategoryAndSave(page, from);

  await expect(page.getByText('共 61 筆', { exact: true })).toBeVisible();
  await expect(rows(page)).toHaveCount(61);
  await expectListQuery(page, { categoryId: from.id });
  expect(new URL(page.url()).searchParams.has('action')).toBe(false);
}

test('adding a transaction from the page button keeps the loaded rows and filters', async ({ authedPage, testUser }) => {
  await expectAddKeepsRowsAndFilters(authedPage, testUser.id, (page) => page.getByRole('banner').getByRole('button', { name: '記一筆' }).click());
});

test.describe('keyboard quick add', () => {
  test.use({ viewport: { width: 900, height: 900 } });

  test('Alt+N opens the same form without losing the loaded rows or filters', async ({ authedPage, testUser }) => {
    await expectAddKeepsRowsAndFilters(authedPage, testUser.id, async (page) => {
      await expect(page.getByRole('banner').getByRole('button', { name: '記一筆' })).toBeEnabled();
      await page.keyboard.press('Alt+n');
    });
  });
});

test('editing the only transaction of the second batch leaves no empty batch behind', async ({ authedPage: page, testUser }) => {
  const { from, to } = await pickExpenseLeafCategories(page);
  // 51 筆同分類：第二批只有最舊的一筆。
  await seedExpenses(testUser.id, 51, { categoryId: from.id, notes: { 0: 'E2E last page only row' } });

  await page.goto(`/finance/transactions?categoryId=${from.id}`);
  await loadMore(page, 51);
  const target = page.getByRole('row').filter({ hasText: 'E2E last page only row' });
  await recategorizeRow(page, target, to);

  // 改成其他分類後不再符合篩選：清單留下其餘 50 筆，不會回到開頭或變成空白，也沒有多餘的「載入更多」。
  await expect(page.getByText('共 50 筆', { exact: true })).toBeVisible();
  await expect(rows(page)).toHaveCount(50);
  await expect(target).toHaveCount(0);
  await expect(page.getByRole('button', { name: '載入更多' })).toHaveCount(0);
  await expectListQuery(page, { categoryId: from.id });
});

test('the same form records income and transfers with a single save action', async ({ authedPage: page }) => {
  await page.goto('/dashboard');
  const add = page.getByRole('banner').getByRole('button', { name: '記一筆', exact: true });
  await expect(add).toHaveCount(1);
  await add.click();

  const dialog = page.getByRole('dialog');
  await expect(dialog.getByRole('radio', { name: '支出', exact: true })).toBeChecked();
  await pickType(dialog, '收入');
  await dialog.locator('#transaction-amount').fill('245');
  await pickAnyCategory(dialog);
  const incomeRequest = page.waitForRequest(req => new URL(req.url()).pathname === '/api/transactions' && req.method() === 'POST');
  await saveButton(dialog).click();
  expect((await incomeRequest).postDataJSON()).toMatchObject({ type: 'income', amount: 245 });
  await expect(dialog).toBeHidden();

  // The seeded test user already has a cash account. Make a second one for transfer.
  const origin = new URL(page.url()).origin;
  const accountResponse = await page.request.post('/api/accounts', {
    headers: { Origin: origin },
    data: { name: 'UI QA transfer account', category: 'bank', currency: 'TWD', initialBalance: 0 },
  });
  expect(accountResponse.ok(), await accountResponse.text()).toBeTruthy();
  const { id: destination } = await accountResponse.json();
  const accounts = await (await page.request.get('/api/accounts')).json() as Array<{ id: string }>;
  const source = accounts.find(account => account.id !== destination)?.id;
  expect(source).toBeTruthy();

  // Reload account options, then open the existing calendar-style prefilled URL.
  await page.goto('/finance/transactions?action=add&date=2026-01-04');
  await pickType(dialog, '轉帳');
  await dialog.locator('#transaction-amount').fill('18');
  await dialog.getByLabel('轉出帳戶', { exact: false }).selectOption(source!);
  await dialog.getByLabel('轉入帳戶', { exact: false }).selectOption(destination);
  const transferRequest = page.waitForRequest(req => new URL(req.url()).pathname === '/api/transactions/transfer' && req.method() === 'POST');
  await saveButton(dialog).click();
  expect((await transferRequest).postDataJSON()).toMatchObject({
    amount: 18, date: '2026-01-04', fromAccountId: source, toAccountId: destination,
  });
  await expect(dialog).toBeHidden();
});

test('a viewer can open the list without seeing or launching write controls', async ({ authedPage: page, testUser }) => {
  await page.route('**/api/ledgers', route => route.fulfill({
    json: [{ id: 'personal:' + testUser.id, name: 'UI QA', isPersonal: true, isShared: false, role: 'viewer' }],
  }));
  await createE2ETransaction(testUser.id, { amount: 88, note: '檢視者看得到' });
  await page.goto('/finance/transactions?action=add');
  await expect(page.getByRole('combobox', { name: '目前帳本' })).toHaveAccessibleDescription('唯讀');
  await expect(page.getByRole('main').getByRole('button', { name: '記一筆' })).toHaveCount(0);
  await page.keyboard.press('Alt+n');
  await expect(page.getByRole('dialog')).toHaveCount(0);
  await expect(page.getByRole('checkbox')).toHaveCount(0);
  await page.getByRole('row').filter({ hasText: '檢視者看得到' }).click();
  await expect(panel(page)).toContainText('−88');
  await expect(panel(page).getByRole('button', { name: /編輯|刪除|再記|加照片|綁定/ })).toHaveCount(0);
  for (const [path, writeAction] of [['/finance/accounts', '新增帳戶'], ['/finance/budget', '設定預算']]) {
    await page.goto(path);
    await expect(page.getByRole('combobox', { name: '目前帳本' })).toHaveAccessibleDescription('唯讀');
    await expect(page.getByRole('button', { name: writeAction, exact: true })).toHaveCount(0);
  }
});

test('a failed list can retry into filtered empty results and clear the filter', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 30, note: 'E2E 交通' });
  await page.route('**/api/transactions?**', route => route.fulfill({ status: 503, json: { error: 'test' } }), { times: 1 });
  await page.goto('/finance/transactions?keyword=unmatched');
  await expect(page.getByRole('alert').filter({ hasText: '交易清單讀不到' })).toBeVisible();
  await page.getByRole('button', { name: '再試一次' }).click();
  await expect(page.getByText('沒有符合條件的交易')).toBeVisible();
  await page.getByRole('button', { name: '清除篩選' }).click();
  await expect(page.getByText('E2E 交通', { exact: true }).last()).toBeVisible();
});

test('selection survives loading more and an interrupted list cannot submit a batch', async ({ authedPage: page, testUser }) => {
  const { from } = await pickExpenseLeafCategories(page);
  await seedExpenses(testUser.id, 51, { categoryId: from.id });
  await page.goto('/finance/transactions?period=all');
  await rows(page).first().getByRole('checkbox').check();
  await loadMore(page, 51);
  await rows(page).last().getByRole('checkbox').check();
  const bar = page.getByRole('region', { name: '批次操作' });
  await expect(bar).toContainText('已選 2 筆');
  await expect(bar).toContainText('−250'); // 最新的 150 加最舊的 100
  await bar.getByRole('button', { name: '日期' }).click();
  await expect(page.getByRole('button', { name: '改 2 筆' })).toBeVisible();
  await page.route('**/api/transactions?**', route => route.fulfill({ status: 503, json: { error: 'test' } }));
  await page.evaluate(() => window.dispatchEvent(new CustomEvent('assetpilot:data-changed', { detail: { scope: 'transactions:offline-sync' } })));
  // 舊的內容留著看，但不能拿來批次修改。
  await expect(page.getByRole('alert').filter({ hasText: '沒辦法更新，下面是剛才的內容' })).toBeVisible();
  await expect(rows(page)).toHaveCount(51);
  await expect(page.getByRole('button', { name: '改 2 筆' })).toHaveCount(0);
  await expect(bar).toHaveCount(0);
  await expect(page.getByRole('button', { name: '載入更多' })).toHaveCount(0);
});

test('selecting everything is sent in batches within the server limit and can be reduced', async ({ authedPage: page }) => {
  await page.route('**/api/transactions?**', route => {
    const query = new URL(route.request().url()).searchParams;
    const [pageNumber, limit] = [Number(query.get('page')), Number(query.get('limit'))];
    const start = (pageNumber - 1) * limit;
    const data = Array.from({ length: Math.max(0, Math.min(limit, 501 - start)) }, (_, index) => ({
      id: String(start + index), type: 'expense', date: '2026-02-10', amount: 1, note: '測試交易',
    }));
    return route.fulfill({ json: { data, total: 501 } });
  });
  const sent: number[] = [];
  await page.route('**/api/transactions/batch-update', route => {
    const { ids } = route.request().postDataJSON();
    sent.push(ids.length);
    return route.fulfill({ json: { updated: ids.length, affectedIds: ids } });
  });
  const bar = page.getByRole('region', { name: '批次操作' });
  const selectAll = async () => {
    await page.getByRole('table').locator('thead').getByRole('checkbox').check();
    await expect(bar).toContainText('已選 50 筆');
    await bar.getByRole('button', { name: '選取全部 501 筆' }).click();
    await expect(bar).toContainText('已選 501 筆');
  };
  await page.goto('/finance/transactions?period=all');
  await selectAll();
  await bar.getByRole('button', { name: '日期' }).click();
  await page.getByRole('button', { name: '改 501 筆' }).click();
  await expect(page.getByText('已改 501 筆')).toBeVisible();
  expect(sent).toEqual([500, 1]); // 伺服器一次最多 500 筆

  sent.length = 0;
  await selectAll();
  await rows(page).first().getByRole('checkbox').uncheck();
  await bar.getByRole('button', { name: '日期' }).click();
  await page.getByRole('button', { name: '改 500 筆' }).click();
  await expect(page.getByText('已改 500 筆')).toBeVisible();
  expect(sent).toEqual([500]);
});

const originHeader = (baseURL?: string) => ({ Origin: new URL(baseURL!).origin });

async function createAccount(page: Page, baseURL: string | undefined, name: string, currency: string): Promise<string> {
  const created = await page.request.post('/api/accounts', { headers: originHeader(baseURL), data: { name, category: 'bank', currency, initialBalance: 0 } });
  expect(created.ok(), await created.text()).toBeTruthy();
  return (await created.json()).id;
}

/** 第一次送出得到 504。reached 代表伺服器其實有收到。 */
async function loseFirstReply(page: Page, url: string, reached = true) {
  let lost = false;
  await page.route(url, async (route) => {
    if (route.request().method() !== 'POST' || lost) return route.fallback();
    lost = true;
    if (reached) await route.fetch();
    await route.fulfill({ status: 504, json: { error: 'gateway timeout' } });
  });
}

async function openTransfer(page: Page, from: string, to: string, amount: string) {
  await page.goto('/finance/transactions?action=add');
  const dialog = page.getByRole('dialog');
  await pickType(dialog, '轉帳');
  await dialog.locator('select[required]').nth(0).selectOption(from);
  await dialog.locator('select[required]').nth(1).selectOption(to);
  await dialog.locator('#transaction-amount').fill(amount);
  await saveButton(dialog).click();
  return dialog;
}

const legs = async (page: Page) => {
  const { items } = await (await page.request.get('/api/transactions')).json();
  return items.map((item: { type: string; accountId: string; currency: string; originalAmount: number }) =>
    `${item.type} ${item.accountId} ${item.currency} ${Number(item.originalAmount)}`).sort();
};

test('美元轉帳先選錯帳戶被拒絕，改對後儲存，仍是美元', async ({ authedPage: page, baseURL }) => {
  const [usdA, usdB, twd] = [await createAccount(page, baseURL, '美元甲', 'USD'), await createAccount(page, baseURL, '美元乙', 'USD'), await createAccount(page, baseURL, '台幣丙', 'TWD')];
  const rates = await page.request.put('/api/exchange-rates', { headers: originHeader(baseURL), data: { rates: [{ currency: 'USD', rateToTwd: 32 }] } });
  expect(rates.ok(), await rates.text()).toBeTruthy();
  const dialog = await openTransfer(page, usdA, twd, '100');
  await expect(dialog.getByText('跨幣別請分開記')).toBeVisible();
  await dialog.locator('select[required]').nth(1).selectOption(usdB);
  await saveButton(dialog).click();
  await expect(dialog).toBeHidden();
  expect(await legs(page)).toEqual([`transfer_in ${usdB} USD 100`, `transfer_out ${usdA} USD 100`]);
});

test('轉帳的回應遺失後改了轉入帳戶再儲存，錢要進新的帳戶', async ({ authedPage: page, baseURL }) => {
  const [a, b, c] = [await createAccount(page, baseURL, '甲', 'TWD'), await createAccount(page, baseURL, '乙', 'TWD'), await createAccount(page, baseURL, '丙', 'TWD')];
  await loseFirstReply(page, '**/api/transactions/transfer');
  const dialog = await openTransfer(page, a, b, '120');
  await expect(dialog.getByText('gateway timeout')).toBeVisible();
  await dialog.locator('select[required]').nth(1).selectOption(c);
  await saveButton(dialog).click();
  await expect(dialog).toBeHidden();
  expect(await legs(page)).toEqual([`transfer_in ${c} TWD 120`, `transfer_out ${a} TWD 120`]);
});

test('回應遺失後改了金額又斷線時，請使用者連線後再存，最後只有新的那一筆', async ({ authedPage: page }) => {
  await loseFirstReply(page, '**/api/transactions');
  await page.goto('/finance/transactions?action=add');
  const dialog = page.getByRole('dialog');
  const save = saveButton(dialog);
  await dialog.locator('#transaction-amount').fill('120');
  await pickAnyCategory(dialog);
  await save.click();
  await expect(dialog.getByText('gateway timeout')).toBeVisible();
  await page.unroute('**/api/transactions');
  await page.route('**/api/transactions', (route) => (route.request().method() === 'POST' ? route.abort('internetdisconnected') : route.fallback()));
  await dialog.locator('#transaction-amount').fill('150');
  await save.click();
  await expect(dialog.getByText('上次可能已經記好，目前無法確認')).toBeVisible();
  await page.unroute('**/api/transactions');
  await save.click();
  await expect(dialog).toBeHidden();
  const { items } = await (await page.request.get('/api/transactions')).json();
  expect(items.map((item: { amount: number }) => Number(item.amount))).toEqual([150]);
});

test('回應遺失後改成轉帳再儲存，原本的支出不會留著', async ({ authedPage: page, baseURL }) => {
  const [a, b] = [await createAccount(page, baseURL, '甲', 'TWD'), await createAccount(page, baseURL, '乙', 'TWD')];
  await loseFirstReply(page, '**/api/transactions');
  await page.goto('/finance/transactions?action=add');
  const dialog = page.getByRole('dialog');
  await dialog.locator('#transaction-amount').fill('120');
  await pickAnyCategory(dialog);
  await saveButton(dialog).click();
  await expect(dialog.getByText('gateway timeout')).toBeVisible();
  await pickType(dialog, '轉帳');
  await dialog.locator('select[required]').nth(0).selectOption(a);
  await dialog.locator('select[required]').nth(1).selectOption(b);
  await saveButton(dialog).click();
  await expect(dialog).toBeHidden();
  expect(await legs(page)).toEqual([`transfer_in ${b} TWD 120`, `transfer_out ${a} TWD 120`]);
});

test('回應遺失後內容沒改就重按，或直接關掉表單，都看得到已經記好的那一筆', async ({ authedPage: page }) => {
  await loseFirstReply(page, '**/api/transactions');
  await page.goto('/finance/transactions?action=add');
  const dialog = page.getByRole('dialog');
  await dialog.locator('#transaction-amount').fill('120');
  await pickAnyCategory(dialog);
  await saveButton(dialog).click();
  await expect(dialog.getByText('gateway timeout')).toBeVisible();
  await expect(page.locator('#main-content').getByText('−120').first()).toBeAttached(); // 後面的清單已經更新
  await saveButton(dialog).click();
  await expect(dialog).toBeHidden();
  const { items } = await (await page.request.get('/api/transactions')).json();
  expect(items.map((item: { amount: number }) => Number(item.amount))).toEqual([120]);
});

test('伺服器已經記好但回應變成 504，改了金額重按儲存，只有一筆而且是新的金額', async ({ authedPage: page }) => {
  let lost = false;
  await page.route('**/api/transactions', async (route) => {
    if (route.request().method() !== 'POST' || lost) return route.fallback();
    lost = true;
    await route.fetch(); // 伺服器有收到
    await route.fulfill({ status: 504, json: { error: 'gateway timeout' } });
  });
  await page.goto('/finance/transactions?action=add');
  const dialog = page.getByRole('dialog');
  await dialog.locator('#transaction-amount').fill('120');
  await pickAnyCategory(dialog);
  await saveButton(dialog).click();
  await expect(dialog.getByText('gateway timeout')).toBeVisible();
  await dialog.locator('#transaction-amount').fill('150');
  await saveButton(dialog).click();
  await expect(dialog).toBeHidden();
  const { items } = await (await page.request.get('/api/transactions')).json();
  expect(items.map((item: { amount: number }) => Number(item.amount))).toEqual([150]);
});

test('轉帳也一樣：回應遺失後改了金額重按儲存，兩邊都是新的金額', async ({ authedPage: page, baseURL }) => {
  const created = await page.request.post('/api/accounts', {
    headers: { Origin: new URL(baseURL!).origin }, data: { name: '第二個帳戶', category: 'bank', currency: 'TWD', initialBalance: 0 },
  });
  expect(created.ok(), await created.text()).toBeTruthy();
  let lost = false;
  await page.route('**/api/transactions/transfer', async (route) => {
    if (lost) return route.fallback();
    lost = true;
    await route.fetch();
    await route.fulfill({ status: 504, json: { error: 'gateway timeout' } });
  });
  await page.goto('/finance/transactions?action=add');
  const dialog = page.getByRole('dialog');
  await pickType(dialog, '轉帳');
  // 兩個帳戶同時建立時，先選好的是哪一個不一定，所以兩邊都自己選。
  const first = dialog.locator('#transaction-from option:not([value=""])').filter({ hasNotText: '第二個帳戶' });
  await dialog.locator('#transaction-from').selectOption((await first.first().getAttribute('value'))!);
  await dialog.locator('#transaction-to').selectOption({ label: '第二個帳戶 (TWD)' });
  await dialog.locator('#transaction-amount').fill('120');
  await saveButton(dialog).click();
  await expect(dialog.getByText('gateway timeout')).toBeVisible();
  await dialog.locator('#transaction-amount').fill('150');
  await saveButton(dialog).click();
  await expect(dialog).toBeHidden();
  const { items } = await (await page.request.get('/api/transactions')).json();
  expect(items.map((item: { type: string; amount: number }) => `${item.type} ${Number(item.amount)}`).sort()).toEqual(['transfer_in 150', 'transfer_out 150']);
});

test('回應遺失後只改了分類再儲存，自動綁定的發票要留在這筆支出', async ({ authedPage: page, testUser }) => {
  const categoryId = await createE2EExpenseCategory(testUser.id, '測試午餐', await createE2EExpenseCategory(testUser.id, '測試餐飲'));
  await loseFirstReply(page, '**/api/transactions');
  await page.goto('/finance/transactions?action=add');
  const dialog = page.getByRole('dialog');
  const save = saveButton(dialog);
  const issueDate = await dialog.locator('#transaction-date').inputValue();
  const invoiceId = await importInvoice(testUser.id, {
    number: 'AB00660120', issueDate, seller: '測試商店', total: 120,
    items: [{ name: '便當', quantity: '1', unitPrice: '120', subtotal: '120' }],
  });
  const bound = async () => (await query('SELECT transaction_id FROM expense_invoices WHERE id = $1', [invoiceId]))[0].transaction_id;
  await dialog.locator('#transaction-amount').fill('120');
  await pickAnyCategory(dialog);
  await save.click();
  await expect(dialog.getByText('gateway timeout')).toBeVisible();
  expect(await bound(), '前提：第一次送出後已經自動綁定').toBeTruthy();
  await pickCategory(dialog, { id: categoryId, name: '測試午餐' });
  await save.click();
  await expect(dialog).toBeHidden();
  const { items } = await (await page.request.get('/api/transactions')).json();
  expect(items.map((item: { amount: number }) => Number(item.amount))).toEqual([120]);
  expect(await bound()).toBe(items[0].id);
});

test('504 時伺服器沒收到，重按後才被拒絕；改對帳戶再儲存要能存', async ({ authedPage: page, baseURL }) => {
  const [usdA, usdB, twd] = [await createAccount(page, baseURL, '美元甲', 'USD'), await createAccount(page, baseURL, '美元乙', 'USD'), await createAccount(page, baseURL, '台幣丙', 'TWD')];
  const rates = await page.request.put('/api/exchange-rates', { headers: originHeader(baseURL), data: { rates: [{ currency: 'USD', rateToTwd: 32 }] } });
  expect(rates.ok(), await rates.text()).toBeTruthy();
  await loseFirstReply(page, '**/api/transactions/transfer', false);
  await page.goto('/finance/transactions?action=add');
  const dialog = page.getByRole('dialog');
  await pickType(dialog, '轉帳');
  await dialog.locator('select[required]').nth(0).selectOption(usdA);
  await dialog.locator('select[required]').nth(1).selectOption(twd);
  await dialog.locator('#transaction-amount').fill('100');
  const confirm = saveButton(dialog);
  await confirm.click();
  await expect(dialog.getByText('gateway timeout')).toBeVisible();
  await confirm.click();
  await expect(dialog.getByText('跨幣別請分開記')).toBeVisible();
  await dialog.locator('select[required]').nth(1).selectOption(usdB);
  await confirm.click();
  await expect(dialog).toBeHidden();
});

test('舊的那一筆刪掉後，新的內容被拒絕：清單不能還顯示已經刪掉的那一筆', async ({ authedPage: page, baseURL }) => {
  const [a, b, usd] = [await createAccount(page, baseURL, '甲', 'TWD'), await createAccount(page, baseURL, '乙', 'TWD'), await createAccount(page, baseURL, '美元', 'USD')];
  await loseFirstReply(page, '**/api/transactions/transfer');
  await page.goto('/finance/transactions?action=add');
  const dialog = page.getByRole('dialog');
  await pickType(dialog, '轉帳');
  await dialog.locator('select[required]').nth(0).selectOption(a);
  await dialog.locator('select[required]').nth(1).selectOption(b);
  await dialog.locator('#transaction-amount').fill('4321');
  const confirm = saveButton(dialog);
  await confirm.click();
  await expect(dialog.getByText('gateway timeout')).toBeVisible();
  await expect(page.locator('#main-content').getByText(/4,321/).first()).toBeAttached();
  await dialog.locator('select[required]').nth(1).selectOption(usd);
  await confirm.click();
  await expect(dialog.getByText('跨幣別請分開記')).toBeVisible();
  await dialog.getByRole('button', { name: '取消', exact: true }).click();
  await expect(dialog).toBeHidden();
  const { items } = await (await page.request.get('/api/transactions')).json();
  if (items.length === 0) await expect(page.getByText(/4,321/)).toHaveCount(0);
});

const amounts = async (page: Page) =>
  (await (await page.request.get('/api/transactions')).json()).items.map((item: { amount: number }) => Number(item.amount));

/** 依序決定每次 POST 或 PUT 的結果：lost＝伺服器有記但回應 504，down＝伺服器有記但連線中斷，其餘照常。 */
async function loseReplies(page: Page, method: string, url: string, steps: string[]) {
  await page.route(url, async (route) => {
    if (route.request().method() !== method) return route.fallback();
    const step = steps.shift();
    if (!step) return route.fallback();
    await route.fetch();
    if (step === 'down') return route.abort('connectionreset');
    await route.fulfill({ status: 504, json: { error: `${method} 逾時` } });
  });
}

test('更新的回應也遺失後改回原本的金額，帳上要是畫面上的金額', async ({ authedPage: page }) => {
  await loseReplies(page, 'POST', '**/api/transactions', ['lost']);
  await loseReplies(page, 'PUT', '**/api/transactions/*', ['lost']);
  await page.goto('/finance/transactions?action=add');
  const dialog = page.getByRole('dialog');
  const save = saveButton(dialog);
  await dialog.locator('#transaction-amount').fill('120');
  await pickAnyCategory(dialog);
  await save.click();
  await expect(dialog.getByText('POST 逾時')).toBeVisible();
  await dialog.locator('#transaction-amount').fill('150');
  await save.click();
  await expect(dialog.getByText('PUT 逾時')).toBeVisible();
  await dialog.locator('#transaction-amount').fill('120');
  await save.click();
  await expect(dialog).toBeHidden();
  expect(await amounts(page)).toEqual([120]);
});

test('連線中斷又存不進離線佇列，改了金額再儲存，帳上要是新的金額', async ({ authedPage: page }) => {
  await page.addInitScript(() => {
    const setItem = Storage.prototype.setItem;
    Storage.prototype.setItem = function (key: string, value: string) {
      if (key.startsWith('assetpilot.offlineQueue.') && value.includes('payload')) throw new DOMException('full', 'QuotaExceededError');
      setItem.call(this, key, value);
    };
  });
  await loseReplies(page, 'POST', '**/api/transactions', ['down']);
  await page.goto('/finance/transactions?action=add');
  const dialog = page.getByRole('dialog');
  const save = saveButton(dialog);
  await dialog.locator('#transaction-amount').fill('120');
  await pickAnyCategory(dialog);
  await save.click();
  await expect(dialog.getByText('無法在此瀏覽器儲存離線資料')).toBeVisible();
  await dialog.locator('#transaction-amount').fill('150');
  await save.click();
  await expect(dialog).toBeHidden();
  expect(await amounts(page)).toEqual([150]);
});
