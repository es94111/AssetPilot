// tests/e2e/accounts-write.test.ts — 帳戶頁會改帳的操作：還款、新增、編輯、刪除、匯率
//
// 重點：畫面說好了，帳上就要真的是那樣；沒收到回應時不能說已經存好，再按一次也不能變成兩筆。
import type { Page, Route } from '@playwright/test';
import { test, expect } from './support/fixtures';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { accountNamed, accounts, bankWithCards, newAccount, PAGE, panel, repay, row } from './support/accountPage';
import { callApi } from './support/api';
import { query } from './support/db';

const TRANSFER = '**/api/transactions/transfer', REPAYMENT = '**/api/accounts/credit-card-repayment';
const amount = (page: Page) => repay(page).getByLabel('還多少');
const submit = (page: Page) => repay(page).getByRole('button', { name: '存好還款' });
const done = (page: Page) => repay(page).getByRole('heading', { name: '還款記好了' });
const transfers = async (page: Page) => (await callApi<{ total: number }>(page, 'GET', '/api/transactions?type=transfer&mergeTransfers=1')).total;
const balance = async (page: Page, name: string) => (await accountNamed(page, name)).balance;
/** 伺服器已經做完，回應卻在路上不見。 */
const lost = async (route: Route) => { await route.fetch(); await route.abort(); };

async function openRepay(page: Page, choice?: RegExp) {
  await page.goto(PAGE);
  await page.getByRole('button', { name: '信用卡還款' }).click();
  if (choice) await repay(page).getByRole('radio', { name: choice }).check();
}

test('只還一張：先看到還完剩多少、扣完剩多少，存好後帳上一樣，另一張不動', async ({ authedPage: page }) => {
  await bankWithCards(page, { 回饋卡: 1200, 旅遊卡: 800 });
  await page.goto(PAGE);
  await row(page, '回饋卡').click();
  await panel(page).getByRole('button', { name: '記錄還款' }).click();
  await expect(repay(page).getByRole('radio', { name: /回饋卡/ })).toBeChecked();
  await expect(repay(page)).toContainText('不會真的付款');
  await amount(page).fill('200+500');
  const preview = repay(page).locator('[data-repay-preview]');
  await expect(preview).toContainText('還完還欠 500');
  await expect(preview).toContainText('扣完剩 49,300');
  await submit(page).click();
  await expect(done(page)).toBeFocused();
  await repay(page).getByRole('button', { name: '完成' }).click();
  await expect(panel(page)).toContainText('NT$500');
  expect([await balance(page, '回饋卡'), await balance(page, '旅遊卡'), await balance(page, '薪轉戶')]).toEqual([-500, -800, 49_300]);
});

test('幾張一起還：照欠款比例分，結果寫的是伺服器記下的金額', async ({ authedPage: page }) => {
  await bankWithCards(page, { 回饋卡: 1200, 旅遊卡: 800 });
  await openRepay(page);
  await expect(repay(page).getByRole('radio', { name: /2 張一起還/ })).toBeChecked();
  await amount(page).fill('1000');
  await submit(page).click();
  await expect(done(page)).toBeVisible();
  await expect(repay(page)).toContainText('還完還欠 600');
  await expect(repay(page)).toContainText('還完還欠 400');
  expect([await balance(page, '回饋卡'), await balance(page, '旅遊卡'), await balance(page, '薪轉戶')]).toEqual([-600, -400, 49_000]);
  await expect(repay(page).getByRole('link', { name: '看這些交易' })).toHaveAttribute('href', /accountId=.+&type=transfer/);
});

test('超過欠款要先勾選才存得進去；改了金額要重新勾', async ({ authedPage: page }) => {
  await bankWithCards(page, { 回饋卡: 1000 });
  await openRepay(page);
  await amount(page).fill('1500');
  const agree = repay(page).getByRole('checkbox', { name: /會多繳 500/ });
  await expect(repay(page).locator('[data-repay-preview]')).toContainText('還完多繳 500');
  await submit(page).click();
  await expect(agree).toBeFocused();
  await expect(repay(page).getByRole('alert')).toContainText('請先勾選');
  expect(await transfers(page)).toBe(0);
  await agree.check();
  await amount(page).fill('1600');
  await expect(repay(page).getByRole('checkbox', { name: /會多繳 600/ })).not.toBeChecked();
  await repay(page).getByRole('checkbox', { name: /會多繳 600/ }).check();
  await submit(page).click();
  await expect(done(page)).toBeVisible();
  expect(await balance(page, '回饋卡')).toBe(600);
});

test('填到一半別處先還了：停下來給看新的欠款，不會多還', async ({ authedPage: page }) => {
  const { bank } = await bankWithCards(page, { 回饋卡: 1000 });
  await openRepay(page);
  await repay(page).getByRole('button', { name: '全部 1,000' }).click();
  await callApi(page, 'POST', '/api/accounts/credit-card-repayment', { fromAccountId: bank, date: '2026-02-10', totalAmount: 700 });
  await submit(page).click();
  await expect(repay(page).getByRole('alert').first()).toContainText('欠款剛才變了');
  await expect(repay(page).getByRole('button', { name: '全部 300' })).toBeVisible();
  await expect(amount(page)).toHaveValue('1,000'); // 填好的金額留著
  expect([await transfers(page), await balance(page, '回饋卡')]).toEqual([1, -300]);
});

test('一起還沒收到回應，其實已經記好：自己確認後說好了，只有一筆', async ({ authedPage: page }) => {
  await bankWithCards(page, { 回饋卡: 1200, 旅遊卡: 800 });
  await page.route(REPAYMENT, lost, { times: 1 });
  await openRepay(page);
  await amount(page).fill('1000');
  await submit(page).click();
  await expect(done(page)).toBeVisible();
  await expect(repay(page)).toContainText('還完還欠 600');
  expect([await transfers(page), await balance(page, '薪轉戶')]).toEqual([2, 49_000]);
});

test('一起還沒送到伺服器：說清楚沒有存進去，金額還在，再存一次只有一筆', async ({ authedPage: page }) => {
  await bankWithCards(page, { 回饋卡: 1200, 旅遊卡: 800 });
  await page.route(REPAYMENT, (route) => route.abort(), { times: 1 });
  await openRepay(page);
  await amount(page).fill('1000');
  await submit(page).click();
  await expect(repay(page).getByRole('alert')).toContainText('剛才那次沒有存進去');
  await expect(amount(page)).toHaveValue('1,000');
  await submit(page).click();
  await expect(done(page)).toBeVisible();
  expect(await transfers(page)).toBe(2);
});

test('一起還問不到有沒有記好時鎖住內容，不給再送，連上後確認', async ({ authedPage: page }) => {
  await bankWithCards(page, { 回饋卡: 1200, 旅遊卡: 800 });
  await openRepay(page);
  await amount(page).fill('1000');
  await page.route(REPAYMENT, async (route) => { await route.fetch(); await route.fulfill({ status: 504, body: '<html>' }); });
  await page.route('**/api/transactions?**', (route) => route.abort());
  await submit(page).click();
  await expect(repay(page).getByRole('button', { name: '確認有沒有存好' })).toBeVisible();
  await expect(submit(page)).toHaveCount(0);
  await expect(amount(page)).toBeDisabled();
  await expect(done(page)).toHaveCount(0);
  await page.unroute('**/api/transactions?**');
  await repay(page).getByRole('button', { name: '確認有沒有存好' }).click();
  await expect(done(page)).toBeVisible();
  expect(await transfers(page)).toBe(2);
});

test('還款帶著識別碼：同一份內容重按用同一個，改過金額換新的，改回來又是原本那個', async ({ authedPage: page }) => {
  await bankWithCards(page, { 回饋卡: 1200, 旅遊卡: 800 });
  const refs: string[] = [];
  await page.route(REPAYMENT, (route) => { refs.push(route.request().postDataJSON().clientRef); return route.abort(); });
  await openRepay(page);
  for (const [at, value] of ['1000', '1000', '900', '1000'].entries()) {
    if (at !== 1) await amount(page).fill(value); // 第二次什麼都不改，直接再按
    await submit(page).click();
    await expect.poll(() => refs.length).toBe(at + 1);
    await expect(repay(page).getByRole('alert')).toContainText('剛才那次沒有存進去');
    await expect(submit(page)).toBeEnabled();
  }
  expect(refs[0]).toMatch(/^[0-9a-f]{32}$/);
  expect([refs[1], refs[3]]).toEqual([refs[0], refs[0]]);
  expect(refs[2]).not.toBe(refs[0]);
  expect(await transfers(page)).toBe(0);
});

test('以為沒存進去、其實晚一點才記好：再按一次伺服器說已經有了，餘額不會多扣一次', async ({ authedPage: page }) => {
  const { bank } = await bankWithCards(page, { 回饋卡: 1200, 旅遊卡: 800 });
  await page.route(REPAYMENT, (route) => route.abort(), { times: 1 });
  await openRepay(page);
  await amount(page).fill('1000');
  await submit(page).click();
  await expect(repay(page).getByRole('alert')).toContainText('剛才那次沒有存進去');
  // 那一次現在才到伺服器。之後同一個識別碼都回傳第一次的結果。
  const first = await callApi<object>(page, 'POST', '/api/accounts/credit-card-repayment', { fromAccountId: bank, date: '2026-02-10', totalAmount: 1000 });
  await page.route(REPAYMENT, (route) => route.fulfill({ json: { ...first, inserted: false } }));
  await expect(submit(page)).toBeEnabled();
  await submit(page).click();
  await expect(repay(page).getByRole('alert')).toContainText('欠款剛才變了');
  await submit(page).click();
  await expect(done(page)).toBeVisible();
  await expect(repay(page)).toContainText('扣完剩 49,000');
  await expect(repay(page)).toContainText('還完還欠 600');
  expect([await transfers(page), await balance(page, '薪轉戶')]).toEqual([2, 49_000]);
});

for (const [name, reply] of [['回應不見', lost], ['200 但不是 JSON', async (route: Route) => { await route.fetch(); await route.fulfill({ status: 200, contentType: 'text/html', body: '<html>Wi-Fi</html>' }); }]] as const) {
  test(`只還一張時${name}：不說已經存好，再確認也只有一筆`, async ({ authedPage: page }) => {
    await bankWithCards(page, { 回饋卡: 1200, 旅遊卡: 800 });
    await page.route(TRANSFER, reply, { times: 1 });
    await openRepay(page, /回饋卡/);
    await amount(page).fill('700');
    await submit(page).click();
    await expect(repay(page).getByRole('alert')).toContainText('不確定有沒有記好');
    await expect(done(page)).toHaveCount(0);
    await repay(page).getByRole('button', { name: '確認有沒有存好' }).click();
    await expect(done(page)).toBeVisible();
    expect([await transfers(page), await balance(page, '回饋卡')]).toEqual([1, -500]);
  });
}

test('外幣卡：兩邊的金額都寫，台幣帳戶只收整數', async ({ authedPage: page }) => {
  await callApi(page, 'PUT', '/api/exchange-rates/USD', { rateToTwd: 32 });
  const bank = await newAccount(page, '薪轉戶', { initialBalance: 50_000 });
  await newAccount(page, '美元卡', { category: 'credit_card', currency: 'USD', initialBalance: -100, linkedBankId: bank });
  await openRepay(page);
  await expect(repay(page)).toContainText('US$100.00');
  await amount(page).fill('1600.5');
  await submit(page).click();
  await expect(repay(page).getByRole('alert')).toContainText('請寫整數');
  await amount(page).fill('1600');
  const preview = repay(page).locator('[data-repay-preview]');
  await expect(preview).toContainText('約 US$50.00');
  await expect(preview).toContainText('還完還欠 約 US$50.00');
  await submit(page).click();
  await expect(done(page)).toBeVisible();
  expect([await balance(page, '美元卡'), await balance(page, '薪轉戶')]).toEqual([-50, 48_400]);
});

const form = (page: Page, name = '新增帳戶') => page.getByRole('dialog', { name });

test('新增信用卡：欄位只在信用卡出現，欠款存成負的，必填沒寫會指出來', async ({ authedPage: page }, testInfo) => {
  await newAccount(page, '薪轉戶');
  await page.goto(PAGE);
  await page.getByRole('button', { name: '新增帳戶' }).click();
  await expect(form(page).getByLabel(/^海外手續費/)).toHaveCount(0);
  await form(page).getByLabel('類型').selectOption('credit_card');
  await assertNoSeriousA11yViolations(page, testInfo, 'account-form');
  await form(page).getByRole('button', { name: '存好' }).click();
  await expect(form(page).getByLabel('帳戶名稱')).toBeFocused();
  await expect(form(page).getByRole('alert')).toContainText('請寫帳戶名稱');
  await form(page).getByLabel('帳戶名稱').fill('回饋卡');
  await form(page).getByLabel(/^期初欠款/).fill('1,200.5');
  await form(page).getByRole('button', { name: '存好' }).click();
  await expect(form(page).getByRole('alert')).toContainText('只能寫整數');
  await form(page).getByLabel(/^期初欠款/).fill('1,200');
  await form(page).getByLabel(/^結帳日/).selectOption('15');
  await form(page).getByLabel(/^扣款帳戶/).selectOption({ label: '薪轉戶' });
  await form(page).getByRole('button', { name: '存好' }).click();
  await expect(form(page)).toBeHidden();
  await expect(row(page, '回饋卡')).toContainText('1,200');
  expect(await accountNamed(page, '回饋卡')).toMatchObject({ balance: -1200, statementClosingDay: 15 });
});

test('外幣帳戶的期初餘額可以寫兩位小數，台幣只收整數', async ({ authedPage: page }) => {
  await page.goto(PAGE);
  await page.getByRole('button', { name: '新增帳戶' }).click();
  await form(page).getByLabel('帳戶名稱').fill('旅費');
  await form(page).getByLabel(/^期初餘額/).fill('1,234.56');
  await form(page).getByRole('button', { name: '存好' }).click();
  await expect(form(page).getByRole('alert')).toContainText('只能寫整數');
  await form(page).getByLabel('幣別').selectOption('USD');
  let sent: { initialBalance?: number } = {};
  await page.route('**/api/accounts', (route) => { if (route.request().method() !== 'POST') return route.continue(); sent = route.request().postDataJSON(); return route.fulfill({ status: 201, json: { id: 'new', ...sent } }); });
  await form(page).getByRole('button', { name: '存好' }).click();
  await expect(form(page)).toBeHidden();
  expect(sent).toMatchObject({ currency: 'USD', initialBalance: 1234.56 });
});

test('新增時沒收到回應：先確認再說，不會變成兩個帳戶', async ({ authedPage: page }) => {
  await page.goto(PAGE);
  await page.getByRole('button', { name: '新增帳戶' }).click();
  await form(page).getByLabel('帳戶名稱').fill('旅費');
  await page.route('**/api/accounts', (route) => (route.request().method() === 'POST' ? lost(route) : route.continue()));
  await form(page).getByRole('button', { name: '存好' }).click();
  await expect(page.getByRole('status').filter({ hasText: '已新增「旅費」' })).toBeVisible();
  expect((await accounts(page)).filter(({ name }) => name === '旅費')).toHaveLength(1);
});

test('新增時沒收到回應，改了內容再送：同一個帳戶換成新的內容', async ({ authedPage: page }) => {
  await page.goto(PAGE);
  await page.getByRole('button', { name: '新增帳戶' }).click();
  await form(page).getByLabel('帳戶名稱').fill('旅費');
  // 伺服器晚一點才存好：第一次送出和之後的確認都還看不到。
  let hidden = true;
  const refs: unknown[] = [];
  await page.route('**/api/accounts', async (route) => {
    if (route.request().method() === 'POST') {
      refs.push(route.request().postDataJSON().clientRef);
      return refs.length === 1 ? lost(route) : route.continue();
    }
    const response = await route.fetch();
    return route.fulfill({ response, json: hidden ? (await response.json()).filter((item: { name: string }) => item.name !== '旅費') : await response.json() });
  });
  await form(page).getByRole('button', { name: '存好' }).click();
  await expect(form(page).getByLabel('帳戶名稱')).toBeEnabled({ timeout: 10_000 }); // 確認完才能再改
  hidden = false;
  await form(page).getByLabel('帳戶名稱').fill('旅行');
  await form(page).getByRole('button', { name: '存好' }).click();
  await expect(page.getByRole('status').filter({ hasText: '已新增「旅行」' })).toBeVisible();
  expect(refs).toEqual([expect.stringMatching(/^[a-f0-9]{32}$/), refs[0]]);
  expect((await accounts(page)).filter(({ name }) => name === '旅費' || name === '旅行').map(({ name }) => name)).toEqual(['旅行']);
});

test('編輯時別處剛改過：並排給看，選自己的才會蓋過去；有交易的帳戶不能換幣別', async ({ authedPage: page }) => {
  const id = await newAccount(page, '薪轉戶', { initialBalance: 100 }), other = await newAccount(page, '錢包', { category: 'cash' });
  await callApi(page, 'POST', '/api/transactions/transfer', { fromId: id, toId: other, amount: 5, date: '2026-02-10' });
  await page.goto(`${PAGE}?account=${id}`);
  await panel(page).getByRole('button', { name: '編輯帳戶' }).click();
  const edit = form(page, '編輯帳戶');
  await expect(edit.getByLabel('幣別')).toBeDisabled();
  await expect(edit).toContainText('已經有 1 筆交易，不能換幣別');
  await edit.getByLabel('帳戶名稱').fill('我改的');
  await callApi(page, 'PATCH', `/api/accounts/${id}`, { name: '別人改的', excludeFromTotal: true });
  await edit.getByRole('button', { name: '存好修改' }).click();
  const conflict = page.getByRole('dialog', { name: '這個帳戶剛才在別的地方改過' });
  await expect(conflict).toContainText('別人改的');
  await expect(conflict).toContainText('我改的');
  expect((await accounts(page)).find((item) => item.id === id)!.name).toBe('別人改的');
  await conflict.getByRole('button', { name: '用我改的' }).click();
  await expect(edit).toBeHidden();
  expect((await accounts(page)).find((item) => item.id === id)).toMatchObject({ name: '我改的', excludeFromTotal: false });
});

test('只改名稱時不會動到舊的期初餘額', async ({ authedPage: page }) => {
  const id = await newAccount(page, '美元', { currency: 'USD', initialBalance: 100 });
  await query('UPDATE accounts SET initial_balance = 100.5 WHERE id = $1', [id]); // 舊版存過小數
  await page.goto(`${PAGE}?account=${id}`);
  await panel(page).getByRole('button', { name: '編輯帳戶' }).click();
  await form(page, '編輯帳戶').getByLabel('帳戶名稱').fill('美元活存');
  await form(page, '編輯帳戶').getByRole('button', { name: '存好修改' }).click();
  await expect(form(page, '編輯帳戶')).toBeHidden();
  expect(await accountNamed(page, '美元活存')).toMatchObject({ initialBalance: 100.5, balance: 100.5 });
});

test('刪除：還有交易的先說明不能刪；可以刪的寫清楚是哪一個，刪完焦點回到清單', async ({ authedPage: page }) => {
  const used = await newAccount(page, '用過的', { initialBalance: 100 }), empty = await newAccount(page, '空的', { initialBalance: 77 });
  await newAccount(page, '回饋卡', { category: 'credit_card', linkedBankId: empty });
  await callApi(page, 'POST', '/api/transactions/transfer', { fromId: used, toId: (await accounts(page)).find(({ id }) => id !== used && id !== empty)!.id, amount: 5, date: '2026-02-10' });
  await page.goto(`${PAGE}?account=${used}`);
  await panel(page).getByRole('button', { name: '刪除帳戶' }).click();
  const blocked = page.getByRole('dialog', { name: '這個帳戶還不能刪' });
  await expect(blocked).toContainText('還有 1 筆交易');
  await expect(blocked.getByRole('button', { name: '刪除' })).toHaveCount(0);
  await blocked.getByRole('button', { name: '關閉' }).first().click();
  await row(page, '空的').click();
  await panel(page).getByRole('button', { name: '刪除帳戶' }).click();
  const confirm = page.getByRole('dialog', { name: '刪除這個帳戶？' });
  await expect(confirm).toContainText(/空的.*77/);
  await expect(confirm).toContainText('有 1 張信用卡從這裡扣款');
  await confirm.getByRole('button', { name: '刪除', exact: true }).click();
  await expect(confirm).toBeHidden();
  await expect(panel(page)).toBeHidden();
  await expect(row(page, '空的')).toHaveCount(0);
  await expect(page.getByRole('heading', { name: /^帳戶 \d+ 個/ })).toBeFocused();
  expect((await accounts(page)).some(({ id }) => id === empty)).toBe(false);
});

test('匯率：補上缺的就算進總資產，只動那一種；可以改、可以刪；自動更新存得住', async ({ authedPage: page }) => {
  await callApi(page, 'PUT', '/api/exchange-rates/USD', { rateToTwd: 32 });
  await newAccount(page, '不丹旅費', { currency: 'BTN', initialBalance: 1000 });
  await page.goto(PAGE);
  const card = page.getByRole('region', { name: '匯率', exact: true });
  await expect(card).toContainText('BTN 還沒有匯率');
  await card.getByRole('button', { name: '填 BTN 匯率' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByLabel(/等於多少台幣/).fill('0');
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog.getByRole('alert')).toContainText('請寫大於 0 的數字');
  await dialog.getByLabel(/等於多少台幣/).fill('0.38');
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog).toBeHidden();
  await expect(row(page, '不丹旅費')).toContainText('約當台幣 380');
  await expect(card).toContainText('32');
  await expect(card).not.toContainText('還沒有匯率');
  await card.getByRole('button', { name: /USD/ }).click();
  await dialog.getByRole('button', { name: '刪除' }).click();
  await expect(dialog).toContainText('刪除美元 USD 的匯率？');
  await dialog.getByRole('button', { name: '刪除' }).click();
  await expect(card.getByRole('button', { name: /USD/ })).toHaveCount(0);
  // 開關失敗會說，並回到原本的樣子。真的打開會連外網更新，這裡只看送出的內容。
  let sent: unknown;
  await page.route('**/api/exchange-rates/settings', (route) => { sent = route.request().postDataJSON(); return route.fulfill({ status: 503, json: { error: 'x' } }); });
  const auto = card.getByRole('switch', { name: '自動更新匯率' });
  await auto.click();
  await expect(page.getByRole('alert').filter({ hasText: '沒有改成功' })).toBeVisible();
  await expect(auto).not.toBeChecked();
  expect(sent).toEqual({ autoUpdate: true });
});
