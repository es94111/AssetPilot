// tests/e2e/accounts.test.ts — 帳戶頁：總資產、清單、明細面板、排序、檢視者與各種螢幕
import { test, expect } from './support/fixtures';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { accountNamed, bankWithCards, group, newAccount, PAGE, panel, row, sheet } from './support/accountPage';
import { callApi } from './support/api';
import { query } from './support/db';
import { forceTheme } from './support/theme';

const money = (value: number) => (value < 0 ? '−' : '') + Math.abs(value).toLocaleString('zh-TW', { maximumFractionDigits: 0 });
interface Home { today: string; netWorth: { total: number; cash: number; stocks: number; debt: number } }

test('總資產和首頁相同，不計入的帳戶、沒有匯率的外幣和證券帳戶的錢都寫出來', async ({ authedPage: page }) => {
  await bankWithCards(page, { 回饋卡: 1200 });
  await newAccount(page, '交割戶', { category: 'securities', initialBalance: 3000 });
  await newAccount(page, '幫媽媽保管', { initialBalance: 9000, excludeFromTotal: true });
  await newAccount(page, '不丹旅費', { currency: 'BTN', initialBalance: 700 });
  const { netWorth } = await callApi<Home>(page, 'GET', '/api/home');
  await page.goto(PAGE);
  const total = page.getByRole('region', { name: '總資產' });
  await expect(total).toContainText(`NT$${money(netWorth.total)}`);
  for (const value of [netWorth.cash, netWorth.stocks, netWorth.debt]) await expect(total.getByRole('definition').filter({ hasText: new RegExp(`^${money(value)}$`) }).first()).toBeVisible();
  expect(netWorth).toMatchObject({ cash: 53_000, debt: -1200 });
  await expect(total).toContainText('含證券帳戶 3,000');
  await expect(total).toContainText('不計入總資產：幫媽媽保管');
  await expect(total).toContainText('不含 BTN，還沒有匯率');

  await expect(group(page, '現金與銀行')).toContainText(/小計\s*50,000/);
  // 只有一個帳戶的那一組，小計就是那一列的數字，不寫兩次。
  await expect(group(page, '信用卡')).not.toContainText('共欠');
  await expect(group(page, '信用卡').getByText('1,200')).toHaveCount(1);
  await expect(group(page, '證券')).not.toContainText('小計');
  await expect(group(page, '證券').getByText('3,000')).toHaveCount(1);
  await expect(row(page, '幫媽媽保管')).toContainText('不計入總資產');
  await expect(row(page, '不丹旅費')).toContainText('沒有匯率，沒算進去');
  // 名稱和餘額只出現一次。
  await expect(page.locator('#main-content').getByText('薪轉戶', { exact: true })).toHaveCount(1);

  await page.goto('/dashboard');
  await expect(page.locator('[data-home-module="netWorth"]')).toContainText(money(netWorth.total));
});

test('信用卡那一列寫出欠多少、哪天結帳、還有幾天、這一期刷了多少，沒有編造繳款截止日', async ({ authedPage: page }) => {
  const { cards } = await bankWithCards(page, { 回饋卡: 1000 });
  await newAccount(page, '沒設定的卡', { category: 'credit_card' });
  const { today } = await callApi<Home>(page, 'GET', '/api/home');
  const categories = await callApi<{ id: string; type: string; parentId: string | null }[]>(page, 'GET', '/api/categories');
  await callApi(page, 'POST', '/api/transactions', { type: 'expense', amount: 345, date: today, accountId: cards['回饋卡'], categoryId: categories.find(({ type, parentId }) => type === 'expense' && parentId)!.id });
  const { cycleEnd } = await accountNamed(page, '回饋卡');
  const days = Math.round((Date.parse(cycleEnd!) - Date.parse(today)) / 86_400_000);
  await page.goto(PAGE);
  const item = row(page, '回饋卡');
  await expect(item).toContainText(/1,345\s*目前欠款/);
  await expect(item).toContainText(days === 0 ? '今天' : `結帳，還有 ${days} 天`);
  await expect(item).toContainText('這一期刷了 345');
  await expect(row(page, '沒設定的卡')).toContainText('設定結帳日，就能看這一期刷了多少');
  await item.click();
  await expect(panel(page)).toContainText('繳款截止日和最低應繳請看銀行帳單');
  await expect(panel(page).getByRole('table', { name: '每期帳單' }).getByRole('row').nth(1)).toContainText('345');
});

test('電腦：明細停在右邊，網址記得是哪一個，Esc 關閉後焦點回到那一列', async ({ authedPage: page }) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  const { bank } = await bankWithCards(page, { 回饋卡: 1000 });
  await page.goto(PAGE);
  await row(page, '薪轉戶').click();
  await expect(panel(page)).toContainText('NT$50,000');
  await expect(page).toHaveURL(new RegExp(`account=${bank}`));
  await panel(page).getByRole('button', { name: /回饋卡/ }).click(); // 從這裡扣款的信用卡
  await expect(panel(page).getByRole('heading', { level: 3 })).toHaveText('回饋卡');
  await expect(row(page, '回饋卡')).toHaveAttribute('aria-pressed', 'true');
  await expect(row(page, '回饋卡')).toBeInViewport();
  await page.keyboard.press('Escape');
  await expect(panel(page)).toBeHidden();
  await expect(row(page, '回饋卡')).toBeFocused();
  await expect(page).toHaveURL(new RegExp(`${PAGE}$`));
  await page.keyboard.press('Enter'); // 用鍵盤打開，焦點跟到面板
  await expect(panel(page)).toBeFocused();
  await page.goto(`${PAGE}?account=${bank}`);
  await expect(panel(page)).toContainText('薪轉戶');
  await page.goto(`${PAGE}?account=not-mine`);
  await expect(panel(page)).toContainText('找不到這個帳戶');
});

test('手機：明細從底部打開，按返回只關掉它', async ({ authedPage: page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  const { bank } = await bankWithCards(page, { 回饋卡: 1000 });
  await page.goto('/dashboard');
  await page.goto(PAGE);
  await row(page, '薪轉戶').click();
  await expect(sheet(page)).toContainText('NT$50,000');
  await expect(page).toHaveURL(new RegExp(`account=${bank}`));
  await page.goBack();
  await expect(sheet(page)).toBeHidden();
  await expect(page).toHaveURL(new RegExp(`${PAGE}$`));
  await expect(row(page, '薪轉戶')).toBeVisible();
});

test('走勢照伺服器給的畫；讀不到時只有那一塊說讀不到', async ({ authedPage: page }) => {
  const { bank, cards } = await bankWithCards(page, { 回饋卡: 900 });
  const points = (values: number[]) => ({ currency: 'TWD', points: values.map((balance, at) => ({ date: ['2026-10-31', '2026-11-30', '2026-12-24'][at], balance, balanceTwd: balance })) });
  await page.route(`**/api/accounts/${bank}/history?months=12`, (route) => route.fulfill({ json: points([0, 48_000, 50_000]) }));
  await page.route(`**/api/accounts/${cards['回饋卡']}/history?months=12`, (route) => route.fulfill({ json: points([-300, -1200, -900]) }));
  await page.goto(PAGE);
  await row(page, '薪轉戶').click();
  await expect(panel(page)).toContainText('比上個月底多 2,000');
  await row(page, '回饋卡').click();
  await expect(panel(page)).toContainText('比上個月底少欠 300');
  await page.route('**/api/accounts/*/history?months=12', (route) => route.fulfill({ status: 503, json: { error: 'x' } }));
  await page.reload();
  await expect(panel(page).getByRole('button', { name: '再試一次' })).toHaveCount(1);
  await expect(panel(page)).toContainText('目前欠款');
});

test('最近交易用帳戶的方向與幣別寫，看全部會連到只看這個帳戶的交易', async ({ authedPage: page }) => {
  const from = await newAccount(page, '美元活存', { currency: 'USD', initialBalance: 100 }), to = await newAccount(page, '美元定存', { currency: 'USD' });
  await callApi(page, 'POST', '/api/transactions/transfer', { fromId: from, toId: to, amount: 12.5, date: '2026-02-10' });
  await page.goto(`${PAGE}?account=${from}`);
  const item = panel(page).getByRole('listitem').filter({ hasText: '美元活存 → 美元定存' });
  await expect(item).toContainText('−US$12.50');
  await row(page, '美元定存').click();
  await expect(item).toContainText('+US$12.50');
  await panel(page).getByRole('link', { name: '看全部' }).click();
  await expect(page).toHaveURL(new RegExp(`/finance/transactions\\?accountId=${to}$`));
  await expect(page.locator('[data-tx]')).toHaveCount(1);
});

test('組內可以自己排，重新整理還記得；選餘額或名稱也記得', async ({ authedPage: page }) => {
  await query("DELETE FROM accounts WHERE user_id = (SELECT user_id FROM accounts WHERE id = $1) AND id <> $1", [await newAccount(page, '甲', { initialBalance: 10 })]);
  await newAccount(page, '乙', { initialBalance: 30 });
  await newAccount(page, '丙', { initialBalance: 20 });
  await query("UPDATE accounts SET created_at = '2026-01-0' || CASE name WHEN '甲' THEN '1' WHEN '乙' THEN '2' ELSE '3' END WHERE name IN ('甲', '乙', '丙')");
  await page.goto(PAGE);
  const names = () => page.locator('[data-account] .type-row').allInnerTexts();
  await expect.poll(names).toEqual(['甲', '乙', '丙']);
  await page.getByRole('button', { name: /^排序/ }).click();
  await page.getByRole('button', { name: '調整順序' }).click();
  await page.getByRole('button', { name: '把「丙」移到最上面' }).click();
  // 移到最上面後那顆不能再按，焦點留在同一列。
  await expect(page.getByRole('button', { name: '把「丙」往下移' })).toBeFocused();
  await page.getByRole('button', { name: '完成' }).click();
  await expect.poll(names).toEqual(['丙', '甲', '乙']);
  await page.reload();
  await expect.poll(names).toEqual(['丙', '甲', '乙']);
  await page.getByRole('button', { name: '排序：自己排' }).click();
  await page.getByRole('button', { name: '餘額多到少' }).click();
  await expect.poll(names).toEqual(['乙', '丙', '甲']);
  await page.reload();
  await expect.poll(names).toEqual(['乙', '丙', '甲']);
});

test('停用的卡片收在最後，可以再啟用', async ({ authedPage: page }) => {
  await bankWithCards(page, { 舊卡: 500 });
  await page.goto(PAGE);
  await row(page, '舊卡').click();
  await panel(page).getByRole('button', { name: '停用卡片' }).click();
  await expect(page.getByRole('status').filter({ hasText: '已停用「舊卡」' })).toBeVisible();
  const folded = page.locator('details').filter({ hasText: '已停用的信用卡' });
  await expect(folded).toContainText('1 個 · 共欠 500'); // 還有欠款，收起來也看得到
  expect((await accountNamed(page, '舊卡')).isActive).toBe(false);
  await panel(page).getByRole('button', { name: '啟用卡片' }).click();
  await expect(folded).toHaveCount(0);
  expect((await accountNamed(page, '舊卡')).isActive).toBe(true);
});

test('檢視者看得到餘額與明細，看不到任何修改的按鈕，也不會叫他去設定', async ({ authedPage: page, testUser }) => {
  await bankWithCards(page, { 回饋卡: 1000 });
  await newAccount(page, '沒設定的卡', { category: 'credit_card', initialBalance: -5 });
  await page.route('**/api/ledgers', (route) => route.fulfill({ json: [{ id: `personal:${testUser.id}`, name: 'QA', isPersonal: true, isShared: false, role: 'viewer', timezone: 'Asia/Taipei' }] }));
  await page.goto(PAGE);
  await expect(row(page, '沒設定的卡')).toContainText('沒有設定結帳日');
  await row(page, '回饋卡').click();
  await expect(panel(page)).toContainText('NT$1,000');
  await expect(page.locator('#main-content').getByRole('button', { name: /^(新增|編輯|刪除|記錄還款|信用卡還款|停用|啟用|設定結帳日|現在更新|填)/ })).toHaveCount(0);
  await expect(page.getByRole('switch')).toHaveCount(0);
});

test('讀取失敗說清楚原因，再試一次就好；讀過之後斷線會留著舊內容', async ({ authedPage: page }) => {
  await bankWithCards(page, { 回饋卡: 1000 });
  await page.route('**/api/accounts', (route) => route.fulfill({ status: 503, json: { error: 'x' } }), { times: 1 });
  await page.goto(PAGE);
  await expect(page.locator('#main-content').getByRole('alert')).toContainText('你的資料都還在，可能是伺服器暫時沒有回應');
  await page.getByRole('button', { name: '再試一次' }).click();
  await expect(row(page, '薪轉戶')).toBeVisible();
  await page.route('**/api/accounts', (route) => route.abort());
  await page.evaluate(() => window.dispatchEvent(new CustomEvent('assetpilot:data-changed', { detail: { scope: 'accounts' } })));
  await expect(page.locator('[data-home-stale]')).toBeVisible();
  await expect(row(page, '薪轉戶')).toBeVisible();
});

test('字級 200%、390 寬時，九位數的總資產不會撐出畫面，也沒有被切掉', async ({ authedPage: page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await newAccount(page, '國泰世華銀行數位帳戶（夫妻共同生活費與孩子教育基金）', { initialBalance: 987_654_321 });
  const session = await page.context().newCDPSession(page);
  await session.send('Page.enable');
  await session.send('Page.setFontSizes', { fontSizes: { standard: 32, fixed: 26 } });
  await page.goto(PAGE);
  await expect(page.getByRole('region', { name: '總資產' })).toContainText('987,654,321');
  const spill = () => page.evaluate(() => {
    const over = [...document.querySelectorAll<HTMLElement>('#main-content .ui-money, .ui-sheet .ui-money')].filter((node) => !node.closest('.sr-only') && node.getBoundingClientRect().right > window.innerWidth + 0.5).length;
    return [document.documentElement.scrollWidth - window.innerWidth, over];
  });
  await expect.poll(spill).toEqual([0, 0]);
  await row(page, '國泰世華').click();
  await expect(sheet(page)).toBeVisible();
  await expect.poll(spill).toEqual([0, 0]);
});

test('隱藏金額時，清單、明細與報讀文字都不會漏出數字', async ({ authedPage: page }) => {
  const { cards } = await bankWithCards(page, { 回饋卡: 13_579 }, 24_680);
  await page.route('**/history?months=12', (route) => route.fulfill({ json: { currency: 'TWD', points: [{ date: '2026-11-30', balance: -13_579, balanceTwd: -13_579 }, { date: '2026-12-24', balance: -24_680, balanceTwd: -24_680 }] } }));
  await page.addInitScript(() => localStorage.setItem('assetpilot.hide-amounts', '1'));
  await page.goto(`${PAGE}?account=${cards['回饋卡']}`);
  await expect(panel(page)).toContainText('•••••');
  await expect(panel(page).getByRole('slider')).toBeVisible();
  const html = await page.locator('body').evaluate((body) => { const copy = body.cloneNode(true) as HTMLElement; copy.querySelectorAll('script').forEach((node) => node.remove()); return copy.innerHTML; });
  expect(html).not.toMatch(/13,?579|24,?680|11,?101/);
});

test('結帳日用帳本時區的今天算：跨過半夜，還有幾天會自己更新', async ({ authedPage: page }) => {
  await bankWithCards(page, { 回饋卡: 1000 });
  const list = await callApi<object[]>(page, 'GET', '/api/accounts');
  await page.route('**/api/accounts', (route) => route.fulfill({ json: list.map((item) => ({ ...item, ...('cycleEnd' in item && item.cycleEnd ? { cycleEnd: '2027-01-02' } : {}) })) }));
  await page.clock.install({ time: new Date('2026-12-31T15:59:20Z') }); // 臺北 12/31 23:59:20
  await page.goto(PAGE);
  await expect(row(page, '回饋卡')).toContainText('1/2 結帳，還有 2 天');
  await page.clock.runFor(61_000);
  await expect(row(page, '回饋卡')).toContainText('1/2 結帳，還有 1 天');
});

for (const theme of ['light', 'dark'] as const) {
  test(`清單與明細沒有重大無障礙問題（${theme}）`, async ({ authedPage: page }, testInfo) => {
    const { cards } = await bankWithCards(page, { 回饋卡: 1000, 旅遊卡: 500 });
    await newAccount(page, '不丹旅費', { currency: 'BTN', initialBalance: 700 });
    await forceTheme(page, theme);
    await page.goto(PAGE);
    await expect(row(page, '回饋卡')).toBeVisible();
    await expect(page.locator('#main-content [aria-busy="true"]')).toHaveCount(0);
    await assertNoSeriousA11yViolations(page, testInfo, `accounts-${theme}`);
    await page.setViewportSize({ width: 390, height: 844 });
    await page.goto(`${PAGE}?account=${cards['回饋卡']}`);
    await expect(sheet(page).getByRole('table')).toBeVisible();
    await assertNoSeriousA11yViolations(page, testInfo, `account-detail-${theme}`);
  });
}
