// tests/e2e/portfolio-plans.test.ts — 定期定額與股票設定
import type { Page } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { callApi } from './support/api';
import { test, expect } from './support/fixtures';
import { SUNDAY, holding, portfolioOf } from './support/portfolio';
import { createE2EStock } from './support/testUser';

test.use({ viewport: { width: 1440, height: 900 }, timezoneId: 'America/New_York' });
test.beforeEach(async ({ authedPage: page }) => { await page.clock.setFixedTime(SUNDAY); });

const plan = (id: string, fields: object = {}) => ({
  id, stockId: 'fake-0050', symbol: '0050', stockName: '元大台灣50', currency: 'TWD', amount: 5000, frequency: 'monthly', startDate: '2026-01-06', lastGenerated: '2026-12-06',
  lastBoughtDate: '2026-12-07', accountId: null, note: '', isActive: true, stopReason: null, stopSince: null, ...fields,
});
const isPlans = (url: URL) => url.pathname === '/api/stock-recurring';
async function open(page: Page, plans: object[]) {
  await page.route((url) => url.pathname === '/api/stocks', (route) => route.fulfill({ json: portfolioOf([holding('0050', '元大台灣50'), holding('2884', '玉山金', { currentPrice: 22.85 }), holding('VOO', 'Vanguard', { market: 'US', currency: 'USD', fxRateToTwd: 32 })]) }));
  await page.route(isPlans, (route) => (route.request().method() === 'GET' ? route.fulfill({ json: plans }) : route.fallback()));
  await page.goto('/stocks/settings');
}
interface Saved { id: string; amount: number; isActive?: boolean; is_active?: number }
const saved = (page: Page) => callApi<Saved[]>(page, 'GET', '/api/stock-recurring');

test('打開就看得到接下來 30 天扣多少、下次是哪天、停住的原因', async ({ authedPage: page }, testInfo) => {
  await open(page, [
    plan('a'), plan('b', { stockId: 'fake-VOO', currency: 'USD', amount: 300, startDate: '2026-01-15', lastGenerated: '2026-12-15' }),
    plan('c', { stockId: 'fake-2884', amount: 20, startDate: '2026-01-10', lastGenerated: '2026-12-10', stopReason: 'amount', stopSince: '2026-12-10' }), plan('d', { stockId: 'fake-2884', isActive: false }),
  ]);
  await expect(page.getByTestId('plans-coming')).toContainText('NT$5,020');
  await expect(page.getByTestId('plans-coming')).toContainText('US$300.00');
  const rows = page.locator('[data-plan]');
  await expect(rows.nth(0)).toContainText('每月 6 日・每次 5,000');
  await expect(rows.nth(0)).toContainText('下次 2027/1/6 週三');
  await expect(rows.nth(1)).toContainText('從 12/10 這一期起沒有買進：每期金額不夠買一股');
  await expect(rows.nth(3)).toContainText('已暫停');
  await expect(page.getByText('暫停期間的不會補買')).toBeVisible();
  await assertNoSeriousA11yViolations(page, testInfo, 'stock-plans');
});

test('新增、修改、暫停、恢復、刪除', async ({ authedPage: page, testUser }) => {
  const stock = await createE2EStock(testUser.id, { symbol: '0050', name: '元大台灣50', market: 'TW' });
  await callApi(page, 'POST', '/api/stocks/batch-price', { updates: [{ stockId: stock.id, currentPrice: 68.4 }] });
  await page.goto('/stocks/settings');
  await page.getByTestId('plans').getByRole('button', { name: '新增定期定額' }).click();
  const form = page.getByRole('dialog', { name: '新增定期定額' });
  await expect(form.getByLabel('從哪天開始')).toHaveValue('2026-12-20');
  await form.getByRole('button', { name: '存好' }).click();
  await expect(form).toContainText('輸入每次要扣的金額');
  const preview = form.getByTestId('plan-preview');
  await form.getByLabel('每次扣款').fill('50');
  await expect(preview).toContainText('買不到 1 股');
  await form.getByLabel('每次扣款').fill('5000');
  await expect(preview).toContainText('73 股');
  await form.getByLabel('從哪天開始').fill('2026-10-05');
  await expect(preview).toContainText('會一次補記 3 次買進');
  await form.getByLabel('從哪天開始').fill('2027-01-05');
  await expect(preview).toContainText('2027/1/5 週二');
  await form.getByRole('button', { name: '存好' }).click();
  await expect(form).toHaveCount(0);
  const row = page.locator('[data-plan="0050"]');
  await expect(row).toContainText('每月 5 日・每次 5,000');

  const toggle = row.getByRole('switch', { name: '元大台灣50 定期定額' });
  await toggle.click();
  await expect(page.getByText('已暫停 元大台灣50 的定期定額')).toBeVisible();
  await expect(toggle).not.toBeChecked();
  await expect(page.getByTestId('plans-coming')).toContainText('沒有要扣的');
  await toggle.click();
  await expect(page.getByText('已恢復 元大台灣50 的定期定額')).toBeVisible();
  await expect(toggle).toBeChecked();

  await row.getByRole('button').click();
  const edit = page.getByRole('dialog', { name: '編輯定期定額' });
  await edit.getByLabel('每次扣款').fill('6000');
  await edit.getByLabel('頻率').selectOption('weekly');
  await edit.getByRole('button', { name: '存好修改' }).click();
  await expect(row).toContainText('每週二・每次 6,000');
  await row.getByRole('button').click();
  await edit.getByRole('button', { name: '刪除', exact: true }).click();
  const confirm = page.getByRole('dialog', { name: '刪除這個定期定額？' });
  await expect(confirm).toContainText('6,000');
  await expect(confirm).toContainText('已經買進的紀錄會留著');
  await confirm.getByRole('button', { name: '刪除', exact: true }).click();
  await expect(row).toHaveCount(0);
  expect(await saved(page)).toHaveLength(0);
});

test('新增沒收到回應時不會變兩個；切換沒收到回應時照帳上的樣子說', async ({ authedPage: page, testUser }) => {
  await createE2EStock(testUser.id, { symbol: '0050', name: '元大台灣50', market: 'TW' });
  let posts = 0;
  await page.route(isPlans, async (route) => {
    if (route.request().method() !== 'POST') return route.fallback();
    posts += 1;
    expect(route.request().postDataJSON().clientRef).toMatch(/^[a-f0-9]{32}$/);
    await route.fetch();
    return route.fulfill({ status: 200, contentType: 'text/html', body: '<h1>維護中</h1>' });
  });
  await page.goto('/stocks/settings');
  await page.getByTestId('plans').getByRole('button', { name: '新增定期定額' }).click();
  const form = page.getByRole('dialog', { name: '新增定期定額' });
  await form.getByLabel('每次扣款').fill('3000');
  await form.getByLabel('從哪天開始').fill('2027-01-05');
  await form.getByRole('button', { name: '存好' }).click();
  await expect(page.getByText(/剛才那次已經存好了/)).toBeVisible();
  expect(posts).toBe(1);
  expect(await saved(page)).toHaveLength(1);

  let patches = 0;
  await page.route(/\/toggle$/, async (route) => { patches += 1; await route.fetch(); return route.fulfill({ status: 504, body: '' }); });
  const toggle = page.getByRole('switch', { name: '元大台灣50 定期定額' });
  await toggle.click();
  await expect(page.getByText('已暫停 元大台灣50 的定期定額')).toBeVisible();
  await expect(toggle).not.toBeChecked();
  expect(patches).toBe(1);
});

test('別處改過的定期定額不會被蓋掉，也不會被刪掉', async ({ authedPage: page, testUser }) => {
  const stock = await createE2EStock(testUser.id, { symbol: '0050', name: '元大台灣50', market: 'TW' });
  const body = { stockId: stock.id, amount: 3000, frequency: 'monthly', startDate: '2027-01-05', accountId: null, note: '' };
  const made = await callApi<{ id: string }>(page, 'POST', '/api/stock-recurring', body);
  await page.goto('/stocks/settings');
  await page.locator('[data-plan="0050"]').getByRole('button').click();
  const edit = page.getByRole('dialog', { name: '編輯定期定額' });
  await edit.getByLabel('每次扣款').fill('9000');
  const elsewhere = (amount: number) => page.request.put(`/api/stock-recurring/${made.id}`, { headers: { Origin: new URL(page.url()).origin }, data: { ...body, amount } });
  expect((await elsewhere(4000)).ok()).toBe(true);
  await edit.getByRole('button', { name: '存好修改' }).click();
  await expect(edit.getByRole('alert')).toContainText('別的地方改過');
  await edit.getByRole('button', { name: '刪除', exact: true }).click();
  const confirm = page.getByRole('dialog', { name: '刪除這個定期定額？' });
  await confirm.getByRole('button', { name: '刪除', exact: true }).click();
  await expect(confirm.getByRole('alert')).toContainText('沒有刪');
  expect(Number((await saved(page))[0].amount)).toBe(4000);
});

test('手續費與稅率用 % 和折填，試算跟著變，不合理的存不了', async ({ authedPage: page }) => {
  await page.goto('/stocks/portfolio');
  const settings = page.getByTestId('stock-settings');
  await expect(settings.getByTestId('fee-example')).toContainText('例如成交 100,000 元：手續費 142 元，賣出股票再加交易稅 300 元');
  await settings.getByRole('button', { name: '修改', exact: true }).click();
  const form = page.getByRole('dialog', { name: '手續費與稅率' });
  await expect(form.getByLabel('手續費率')).toHaveValue('0.1425');
  await form.getByLabel('折扣').fill('11');
  await expect(form).toContainText('最多 10');
  await form.getByRole('button', { name: '存好修改' }).click();
  await expect(form.getByLabel('折扣')).toBeFocused();
  await form.getByLabel('折扣').fill('6');
  await expect(form.getByTestId('fee-example')).toContainText('手續費 85 元');
  await form.getByRole('button', { name: '存好修改' }).click();
  await expect(form).toHaveCount(0);
  await expect(settings.getByTestId('fee-example')).toContainText('手續費 85 元');
  const now = await callApi<{ feeDiscount: number; feeRate: number }>(page, 'GET', '/api/stock-settings');
  expect([now.feeDiscount, now.feeRate]).toEqual([0.6, 0.001425]);
});

test('自己填股價、標示下市；只改一項時不會動到另一項', async ({ authedPage: page, testUser }) => {
  const stock = await createE2EStock(testUser.id, { symbol: '2884', name: '玉山金', market: 'TW' });
  await callApi(page, 'POST', '/api/stocks/batch-price', { updates: [{ stockId: stock.id, currentPrice: 22.85 }] });
  await page.goto('/stocks/portfolio');
  const row = page.locator('[data-status="2884"]');
  await expect(row).toContainText('22.85');
  await row.getByRole('button').click();
  const form = page.getByRole('dialog', { name: '玉山金' });
  await form.getByLabel('每股價格').fill('23.4');
  await form.getByRole('button', { name: '存好修改' }).click();
  await expect(row).toContainText('23.40');
  await row.getByRole('button').click();
  await form.getByRole('switch', { name: '已下市' }).click();
  const sent = page.waitForRequest((request) => request.url().endsWith('/batch-price'));
  await form.getByRole('button', { name: '存好修改' }).click();
  expect((await sent).postDataJSON()).toEqual({ updates: [{ stockId: stock.id, delisted: true }] });
  await expect(row).toContainText('已下市');
  await expect(row).toContainText('23.40');
});

test('換成不同幣別的股票時金額要重填，同幣別的留著', async ({ authedPage: page }) => {
  await open(page, []);
  await page.getByTestId('plans').getByRole('button', { name: '新增定期定額' }).click();
  const form = page.getByRole('dialog', { name: '新增定期定額' }), stock = form.getByLabel('股票', { exact: true });
  await stock.selectOption('fake-0050');
  await form.getByLabel('每次扣款').fill('5000');
  await stock.selectOption('fake-2884');
  await expect(form.getByLabel('每次扣款')).toHaveValue('5000');
  await stock.selectOption('fake-VOO');
  await expect(form.getByLabel('每次扣款（USD）')).toHaveValue('');
});

test('漲跌顏色按了馬上換，重新整理還在', async ({ authedPage: page }) => {
  await page.goto('/stocks/portfolio');
  await page.getByRole('radiogroup', { name: '漲跌顏色' }).getByText('綠漲紅跌').click();
  await expect(page.locator('html')).toHaveAttribute('data-gain', 'green');
  await page.reload();
  await expect(page.getByRole('radio', { name: '綠漲紅跌' })).toBeChecked();
});

test('檢視者看得到計畫與費率，沒有開關和修改；費率讀不到時計畫照樣看得到', async ({ authedPage: page }) => {
  await page.route('**/api/ledgers', async (route) => {
    const response = await route.fetch(), rows = await response.json();
    await route.fulfill({ response, json: rows.map((row: object) => ({ ...row, role: 'viewer', canWrite: false })) });
  });
  await page.route('**/api/stock-settings', (route) => route.fulfill({ status: 500, json: { error: 'x' } }));
  await open(page, [plan('a')]);
  await expect(page.locator('[data-plan]')).toContainText('每月 6 日');
  await expect(page.getByRole('switch')).toHaveCount(0);
  await expect(page.locator('[data-plan]').getByRole('button')).toHaveCount(0);
  await expect(page.getByRole('main').getByRole('button', { name: '新增定期定額' })).toHaveCount(0);
  // 股票設定在持股頁的最下面，從這裡連得過去。
  await page.getByRole('main').getByRole('link', { name: /^股票設定/ }).click();
  await expect(page).toHaveURL(/\/stocks\/portfolio#stock-settings$/);
  await expect(page.getByText('讀不到手續費與稅率')).toBeVisible();
  await expect(page.getByRole('heading', { name: '股票設定' })).toBeInViewport();
  await expect(page.getByRole('switch')).toHaveCount(0);
  await expect(page.locator('[data-status]').getByRole('button')).toHaveCount(0);
  await page.unrouteAll({ behavior: 'ignoreErrors' });
});
