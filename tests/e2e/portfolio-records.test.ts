// tests/e2e/portfolio-records.test.ts — 記買進、記賣出、記股利，以及沒收到回應時不會變兩筆
import type { Page } from '@playwright/test';
import { callApi, createSharedLedger } from './support/api';
import { test, expect } from './support/fixtures';
import { SUNDAY } from './support/portfolio';
import { createE2EStock } from './support/testUser';

test.use({ viewport: { width: 1440, height: 900 }, timezoneId: 'America/New_York' });

interface Trade { id: string; type: string; date: string; shares: number; price: number }
const tradesOf = (page: Page, stockId: string) => callApi<Trade[]>(page, 'GET', `/api/stock-transactions?stockId=${stockId}`);
const isTrades = (url: URL) => url.pathname === '/api/stock-transactions';

/** 台積電，2026/12/1 買 1,000 股、每股 600，現價 650。 */
async function withStock(page: Page, userId: string, trades: object[] = [{ type: 'buy', date: '2026-12-01', shares: 1000, price: 600, fee: 0 }]) {
  await page.clock.setFixedTime(SUNDAY);
  const stock = await createE2EStock(userId, { symbol: '2330', name: '台積電', market: 'TW' });
  for (const trade of trades) await callApi(page, 'POST', '/api/stock-transactions', { stockId: stock.id, ...trade });
  await callApi(page, 'POST', '/api/stocks/batch-price', { updates: [{ stockId: stock.id, currentPrice: 650 }] });
  await page.route(/\/api\/stocks\/[^/]+\/history/, (route) => route.fulfill({ json: { transactions: [], candles: [] } }));
  await page.goto(`/stocks/portfolio?stock=${stock.id}`);
  await expect(page.getByTestId('stock-detail')).toContainText('台積電');
  return stock;
}
const form = (page: Page, name: string) => page.getByRole('dialog', { name, exact: true });
const begin = (page: Page, name: string) => page.getByRole('main').getByRole('button', { name, exact: true }).click();

test('從個股記買進：代號帶好、股價只是建議、寫出手續費和總額，可以復原', async ({ authedPage: page, testUser }) => {
  const stock = await withStock(page, testUser.id);
  await begin(page, '記買進');
  const dialog = form(page, '記買進');
  await expect(dialog).toContainText('台積電 2330');
  await expect(dialog.getByLabel('日期')).toHaveValue('2026-12-20');
  await expect(dialog.getByLabel('每股價格')).toHaveValue('');
  await dialog.getByLabel('每股價格').fill('640.5');
  await dialog.getByLabel('股數').fill('100');
  await expect(dialog.getByLabel('每股價格')).toHaveValue('640.5');
  const preview = dialog.getByTestId('trade-preview');
  // 64,050 × 0.1425% ＝ 91.27，無條件捨去
  await expect(preview.locator('div').filter({ hasText: '成交金額' })).toContainText('64,050');
  await expect(preview.locator('div').filter({ hasText: '手續費' })).toContainText('91');
  await expect(preview.locator('div').filter({ hasText: '要付' })).toContainText('64,141');
  await dialog.getByRole('button', { name: /^用.*650/ }).click();
  await expect(dialog.getByLabel('每股價格')).toHaveValue('650');
  await dialog.getByLabel('每股價格').fill('640.5');
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog).toHaveCount(0);
  await expect(page.getByTestId('stock-facts')).toContainText('1,100');
  const saved = (await tradesOf(page, stock.id)).find((trade) => trade.date === '2026-12-20') as Trade & { fee: number };
  expect({ shares: Number(saved.shares), price: Number(saved.price), fee: Number(saved.fee) }).toEqual({ shares: 100, price: 640.5, fee: 91 });

  await page.getByRole('button', { name: '復原' }).click();
  await expect(page.getByText(/^已復原/)).toBeVisible();
  expect(await tradesOf(page, stock.id)).toHaveLength(1);
});

test('記賣出寫剩幾股和大約賺賠，超過持股存不了', async ({ authedPage: page, testUser }) => {
  const stock = await withStock(page, testUser.id);
  await begin(page, '記賣出');
  const dialog = form(page, '記賣出');
  await expect(dialog).toContainText('最多可以賣 1,000 股');
  await dialog.getByLabel('每股價格').fill('650');
  await dialog.getByLabel('股數').fill('1001');
  await expect(dialog).toContainText('超過持股，這天最多可以賣 1,000 股');
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog.getByLabel('股數')).toBeFocused();
  expect(await tradesOf(page, stock.id)).toHaveLength(1);

  await dialog.getByLabel('股數').fill('400');
  const preview = dialog.getByTestId('trade-preview');
  // 260,000 − 手續費 370 − 交易稅 780 ＝ 258,850；成本 240,000
  await expect(preview.locator('div').filter({ hasText: '會拿回' })).toContainText('258,850');
  await expect(preview.locator('div').filter({ hasText: '大約賺賠' })).toContainText('+18,850');
  await expect(preview.locator('div').filter({ hasText: '之後持有' })).toContainText('600 股');
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog).toHaveCount(0);
  // 畫面估的和伺服器算的一樣。
  const { stocks: [after] } = await callApi<{ stocks: { totalShares: number; realizedPL: number }[] }>(page, 'GET', '/api/stocks');
  expect({ shares: after.totalShares, realized: after.realizedPL }).toEqual({ shares: 600, realized: 18_850 });
});

test('補記以前的賣出時，不能讓後來的賣出變成賣超過', async ({ authedPage: page, testUser }) => {
  await withStock(page, testUser.id, [{ type: 'buy', date: '2026-12-01', shares: 1000, price: 600 }, { type: 'sell', date: '2026-12-10', shares: 800, price: 620 }]);
  await begin(page, '記賣出');
  const dialog = form(page, '記賣出');
  await dialog.getByLabel('日期').fill('2026-12-05');
  await expect(dialog).toContainText('這天最多可以賣 200 股');
  await dialog.getByLabel('日期').fill('2026-11-01');
  await dialog.getByLabel('股數').fill('1');
  await expect(dialog).toContainText('這天沒有持股可以賣');
});

for (const [name, reply] of [
  ['504', { status: 504, body: 'gateway timeout' }],
  ['200 但不是 JSON', { status: 200, contentType: 'text/html', body: '<h1>維護中</h1>' }],
] as const) {
  test(`存到了但回應是 ${name}：查出已經存好，不會變兩筆`, async ({ authedPage: page, testUser }) => {
    const stock = await withStock(page, testUser.id);
    let posts = 0;
    await page.route(isTrades, async (route) => {
      if (route.request().method() !== 'POST') return route.fallback();
      posts += 1;
      await route.fetch();
      return route.fulfill(reply);
    });
    await begin(page, '記買進');
    const dialog = form(page, '記買進');
    await dialog.getByLabel('股數').fill('7');
    await dialog.getByLabel('每股價格').fill('601');
    await dialog.getByRole('button', { name: '存好' }).click();
    await expect(page.getByText(/剛才那次已經存好了/)).toBeVisible();
    await expect(dialog).toHaveCount(0);
    expect(posts).toBe(1);
    expect((await tradesOf(page, stock.id)).filter((trade) => Number(trade.shares) === 7)).toHaveLength(1);
  });
}

test('不確定有沒有存好時鎖住內容，只能先查；確定沒有才能再送', async ({ authedPage: page, testUser }) => {
  const stock = await withStock(page, testUser.id);
  let down = true, posts = 0;
  await page.route(isTrades, async (route) => {
    if (route.request().method() === 'POST') {
      posts += 1;
      return posts === 1 ? route.fulfill({ status: 504, body: '' }) : route.fallback();
    }
    return down && posts ? route.abort() : route.fallback();
  });
  await begin(page, '記買進');
  const dialog = form(page, '記買進');
  await dialog.getByLabel('股數').fill('7');
  await dialog.getByLabel('每股價格').fill('601');
  await dialog.getByRole('button', { name: '存好' }).click();
  const check = dialog.getByRole('button', { name: '查一下有沒有存好' });
  await expect(check).toBeVisible();
  await expect(dialog.getByLabel('股數')).toBeDisabled();
  await expect(dialog.getByRole('button', { name: '存好', exact: true })).toHaveCount(0);

  down = false;
  await check.click();
  await expect(dialog).toContainText('剛才那一筆沒有存到');
  await expect(dialog.getByLabel('股數')).toHaveValue('7');
  await dialog.getByRole('button', { name: '存好', exact: true }).click();
  await expect(dialog).toHaveCount(0);
  expect(posts).toBe(2);
  expect((await tradesOf(page, stock.id)).filter((trade) => Number(trade.shares) === 7)).toHaveLength(1);
});

test('第一筆在改過內容、再送的那一刻才寫好：帳上只有一筆，而且是現在的內容', async ({ authedPage: page, testUser }) => {
  const stock = await withStock(page, testUser.id);
  const bodies: string[] = [];
  await page.route(isTrades, async (route) => {
    if (route.request().method() !== 'POST') return route.fallback();
    bodies.push(route.request().postData()!);
    if (bodies.length === 1) return route.fulfill({ status: 504, body: '' });
    await route.fetch({ postData: bodies[0] }); // 第一筆這時才寫好
    return route.fallback();
  });
  await begin(page, '加入');
  await page.getByRole('menuitem', { name: /記買進/ }).click();
  const dialog = form(page, '記買進'), pick = dialog.getByLabel('股票', { exact: true });
  await pick.selectOption(stock.id);
  await dialog.getByLabel('股數').fill('7');
  await dialog.getByLabel('每股價格').fill('601');
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog).toContainText('剛才那一筆沒有存到');
  // 那一筆可能晚一點才存好，換股票會改到別檔的紀錄。
  await expect(pick).toBeDisabled();
  await expect(dialog).toContainText('先不能換股票');
  await dialog.getByLabel('股數').fill('8');
  await dialog.getByRole('button', { name: '存好', exact: true }).click();
  await expect(dialog).toHaveCount(0);
  await expect(page.getByText(/剛才那次已經存好了/)).toBeVisible();
  const refs = bodies.map((body) => JSON.parse(body).clientRef);
  expect(refs[0]).toMatch(/^[a-f0-9]{32}$/);
  expect(refs).toEqual([refs[0], refs[0]]);
  const saved = await tradesOf(page, stock.id);
  expect(saved.map((trade) => Number(trade.shares)).sort((a, b) => a - b)).toEqual([8, 1000]);
});

test('離線和伺服器拒絕時內容留著，關掉前會先問', async ({ authedPage: page, testUser }) => {
  await withStock(page, testUser.id);
  await begin(page, '記買進');
  const dialog = form(page, '記買進');
  await dialog.getByLabel('股數').fill('7');
  await dialog.getByLabel('每股價格').fill('601');
  await page.context().setOffline(true);
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog.getByRole('alert')).toContainText('連不上網路，還沒有存');
  await page.context().setOffline(false);
  await page.route(isTrades, (route) => route.request().method() === 'POST' ? route.fulfill({ status: 403, json: { error: 'forbidden' } }) : route.fallback());
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog.getByRole('alert')).toContainText('你只能看這本帳本');
  await expect(dialog.getByLabel('股數')).toHaveValue('7');
  await page.keyboard.press('Escape');
  await expect(page.getByRole('dialog', { name: '放棄這次的修改？' })).toBeVisible();
  await page.getByRole('button', { name: '繼續編輯' }).click();
  await expect(dialog.getByLabel('股數')).toHaveValue('7');
});

test('打開表單後切到別的帳本，還是存進原本那一本', async ({ authedPage: page, testUser }) => {
  const shared = await createSharedLedger(page, '家裡');
  const stock = await withStock(page, testUser.id);
  const sent: (string | undefined)[] = [];
  page.on('request', (request) => { if (request.method() === 'POST' && isTrades(new URL(request.url()))) sent.push(request.headers()['x-ledger-id']); });
  await begin(page, '記買進');
  const dialog = form(page, '記買進');
  await dialog.getByLabel('股數').fill('7');
  await dialog.getByLabel('每股價格').fill('601');
  // 另一個分頁切換帳本，會改到同一份設定。
  await page.evaluate((id) => { for (const key of Object.keys(localStorage)) if (/ledger/i.test(key)) localStorage.setItem(key, id); }, shared.id);
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog).toHaveCount(0);
  expect(sent).toHaveLength(1);
  expect(sent[0]).not.toBe(shared.id);
  expect(await tradesOf(page, stock.id)).toHaveLength(2);
});

test('編輯和刪除一筆買賣，刪除前寫清楚是哪一筆', async ({ authedPage: page, testUser }) => {
  const stock = await withStock(page, testUser.id);
  const record = page.locator('[data-record="trade"]').getByRole('button');
  await record.click();
  await form(page, '編輯買進').getByLabel('股數').fill('900');
  await page.getByRole('button', { name: '存好修改' }).click();
  await expect(record).toContainText('買進 900 股');

  await record.click();
  await form(page, '編輯買進').getByRole('button', { name: '刪除', exact: true }).click();
  const confirm = page.getByRole('dialog', { name: '刪除這筆紀錄？' });
  await expect(confirm).toContainText('台積電 買進 900 股');
  await expect(confirm).toContainText('2026/12/01');
  await expect(confirm).toContainText('540,000');
  await confirm.getByRole('button', { name: '刪除', exact: true }).click();
  await expect(confirm).toHaveCount(0);
  await expect(page.getByText('還沒有買賣或股利紀錄')).toBeVisible();
  expect(await tradesOf(page, stock.id)).toHaveLength(0);
});

test('別處改過的那一筆不會被蓋掉', async ({ authedPage: page, testUser }) => {
  const stock = await withStock(page, testUser.id);
  await page.locator('[data-record="trade"]').getByRole('button').click();
  const dialog = form(page, '編輯買進');
  await dialog.getByLabel('股數').fill('900');
  const [trade] = await tradesOf(page, stock.id);
  const { origin } = new URL(page.url());
  const changed = await page.request.put(`/api/stock-transactions/${trade.id}`, { headers: { Origin: origin }, data: { stockId: stock.id, type: 'buy', date: '2026-12-01', shares: 1200, price: 600 } });
  expect(changed.ok()).toBe(true);
  await dialog.getByRole('button', { name: '存好修改' }).click();
  await expect(dialog.getByRole('alert')).toContainText('剛才在別的地方改過');
  expect(Number((await tradesOf(page, stock.id))[0].shares)).toBe(1200);
});

test('記股利要選帳戶，存好後算進總報酬', async ({ authedPage: page, testUser }) => {
  const account = await callApi<{ id: string }>(page, 'POST', '/api/accounts', { name: 'E2E 交割戶', initialBalance: 0, currency: 'TWD', accountType: '銀行', category: 'bank' });
  const stock = await withStock(page, testUser.id);
  await begin(page, '記股利');
  const dialog = form(page, '記股利');
  await dialog.getByLabel(/^現金股利/).fill('4500');
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog).toContainText('選股利入帳的帳戶');
  await dialog.getByLabel(/帳戶/).selectOption(account.id);
  await dialog.getByRole('button', { name: '存好' }).click();
  await expect(dialog).toHaveCount(0);
  await expect(page.getByTestId('stock-facts').locator('div').filter({ hasText: '已領股利' })).toContainText('4,500');
  expect(await callApi<unknown[]>(page, 'GET', `/api/stock-dividends?stockId=${stock.id}`)).toHaveLength(1);
});

test('加入新股票、改名稱與類型、標示下市、刪除', async ({ authedPage: page, testUser }) => {
  await withStock(page, testUser.id);
  await page.route('**/api/stocks/quote?*', (route) => route.fulfill({ json: { status: 'ok', name: '元大台灣50', stockType: 'etf', currentPrice: 68.4, dataDate: '2026-12-18' } }));
  await begin(page, '加入');
  await page.getByRole('menuitem', { name: /只加入股票/ }).click();
  const add = page.getByRole('dialog', { name: '只加入股票' });
  await add.getByLabel('股票代號').fill('0050');
  await add.getByLabel('名稱').focus();
  await expect(add.getByLabel('名稱')).toHaveValue('元大台灣50');
  await expect(add.getByLabel('類型')).toHaveValue('etf');
  await add.getByRole('button', { name: '存好' }).click();
  await expect(add).toHaveCount(0);

  // 清單更新前後都停在剛加入的那一檔。
  const detail = page.getByTestId('stock-detail');
  await expect(page.locator('[data-stock="0050"]')).toHaveAttribute('aria-pressed', 'true');
  await expect(detail.getByRole('heading', { name: /元大台灣50/ })).toBeVisible();
  const pick = async (name: string) => { await begin(page, '更多動作'); await page.getByRole('menuitem', { name }).click(); };
  await pick('改名稱與類型');
  const rename = page.getByRole('dialog', { name: '改名稱與類型' });
  await rename.getByLabel('名稱').fill('台灣五十');
  await rename.getByRole('button', { name: '存好修改' }).click();
  await expect(detail.getByRole('heading', { name: /台灣五十/ })).toBeVisible();
  await pick('標示為已下市');
  await expect(detail).toContainText('已下市');
  await page.getByRole('button', { name: '復原' }).click();
  await expect(detail).not.toContainText('已下市');

  await pick('刪除這檔股票');
  const confirm = page.getByRole('dialog', { name: '刪除這檔股票？' });
  await expect(confirm).toContainText('台灣五十');
  await confirm.getByRole('button', { name: '刪除', exact: true }).click();
  await expect(page.locator('[data-stock="0050"]')).toHaveCount(0);
  await expect(page.locator('[data-stock="2330"]')).toBeVisible();
});

test('刪除股票前寫出會一起刪掉幾筆', async ({ authedPage: page, testUser }) => {
  await withStock(page, testUser.id);
  await begin(page, '更多動作');
  await page.getByRole('menuitem', { name: '刪除這檔股票' }).click();
  const confirm = page.getByRole('dialog', { name: '刪除這檔股票？' });
  await expect(confirm).toContainText('1 筆買賣和 0 筆股利會一起刪掉');
  await confirm.getByRole('button', { name: '取消' }).click();
  await expect(page.locator('[data-stock="2330"]')).toBeVisible();
});
