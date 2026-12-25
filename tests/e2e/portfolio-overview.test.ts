// tests/e2e/portfolio-overview.test.ts — 投資總覽：總市值、漲跌、清單、個股頁
import { test, expect } from './support/fixtures';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { FRIDAY, SUNDAY, candles, holding, openPortfolio, portfolioOf, threeHoldings } from './support/portfolio';

test.use({ viewport: { width: 1440, height: 900 }, timezoneId: 'America/New_York' });
test.beforeEach(async ({ authedPage: page }) => { await page.clock.setFixedTime(SUNDAY); });

test('頁首的等式加得起來，週末的漲跌寫是星期五的', async ({ authedPage: page }) => {
  await openPortfolio(page, portfolioOf(threeHoldings()));
  // 146,550 + 180,000 + 1,400 × 32
  await expect(page.getByTestId('total-value')).toHaveText('NT$371,350');
  const summary = page.getByRole('region', { name: '投資總覽' });
  await expect(summary).toContainText(/440.*0\.12%.*週五/);
  await expect(summary).not.toContainText('今天');
  const total = page.getByTestId('total-return');
  for (const [label, amount] of [['總報酬（含股利）', '+30,700'], ['帳面損益', '+29,000'], ['已賣出損益', '−1,500'], ['已領股利', '+3,200']]) {
    await expect(total.locator('div').filter({ hasText: label })).toContainText(amount);
  }
});

test('還沒有漲跌、漲跌不完整、當天的漲跌分得出來', async ({ authedPage: page }) => {
  let answer = portfolioOf(threeHoldings(), { dayChangeTwd: null, dayChangePercent: null, dayChangeComplete: false, dayDate: null });
  await openPortfolio(page, (route: { fulfill: (reply: object) => unknown }) => route.fulfill({ json: answer }));
  const summary = page.getByRole('region', { name: '投資總覽' });
  await expect(summary).toContainText('今天的漲跌還沒有資料');

  const [first, second, third] = threeHoldings();
  answer = portfolioOf([first, { ...second, dayChange: null, dayChangePercent: null } as unknown as typeof second, third], { dayChangeComplete: false });
  await page.reload();
  await expect(summary).toContainText('少了 1 檔的漲跌，還沒有資料');
  await expect(page.locator('[data-stock="2603"]')).not.toContainText('0%');

  answer = portfolioOf(threeHoldings(), { dayDate: '2026-12-20' });
  await page.reload();
  await expect(summary).toContainText(/0\.12%.*今天/);
});

test('伺服器還在查漲跌時，過幾秒自己補上，不用重新整理', async ({ authedPage: page }) => {
  await page.clock.install({ time: SUNDAY });
  const [first, second, third] = threeHoldings(), unknown = { dayChange: null, dayChangePercent: null, dayGainTwd: null } as unknown as typeof second;
  const partly = portfolioOf([first, { ...second, ...unknown }, { ...third, ...unknown }], { dayChangeTwd: 1800, dayChangeComplete: false, dayChangePending: true });
  let reads = 0;
  await openPortfolio(page, (route: { fulfill: (reply: object) => unknown }) => { reads += 1; return route.fulfill({ json: reads < 3 ? partly : portfolioOf(threeHoldings(), { dayChangePending: false }) }); });
  const summary = page.getByRole('region', { name: '投資總覽' });
  await expect(summary).toContainText('正在查今天的漲跌');
  await expect(summary).not.toContainText('1,800'); // 只有一部分的合計先不寫
  await expect(page.getByTestId('total-value')).toHaveText('NT$371,350');
  const before = reads;
  await page.clock.runFor(3500);
  await expect.poll(() => reads).toBe(before + 1);
  for (let i = 0; i < 4 && reads < 3; i++) await page.clock.runFor(8500);
  await expect(summary).toContainText(/440.*0\.12%.*週五/);
  await expect(summary).not.toContainText('正在查');
  const after = reads;
  await page.clock.runFor(120_000);
  expect(reads).toBe(after); // 查好了就不再讀
});

test('一直查不到漲跌時，等一陣子就停，寫清楚少了哪些', async ({ authedPage: page }) => {
  await page.clock.install({ time: SUNDAY });
  const [first, second, third] = threeHoldings();
  let reads = 0;
  await openPortfolio(page, (route: { fulfill: (reply: object) => unknown }) => { reads += 1; return route.fulfill({ json: portfolioOf([first, { ...second, dayChange: null, dayChangePercent: null } as unknown as typeof second, third], { dayChangeComplete: false, dayChangePending: true }) }); });
  const summary = page.getByRole('region', { name: '投資總覽' });
  await expect(summary).toContainText('正在查今天的漲跌');
  for (let i = 0; i < 14; i++) { const now = reads; await page.clock.runFor(21_000); await expect.poll(() => reads, { timeout: 2000 }).toBeGreaterThan(now).catch(() => undefined); }
  await expect(summary).toContainText('少了 1 檔的漲跌，還沒有資料');
  const last = reads;
  await page.clock.runFor(120_000);
  expect(reads).toBe(last);
});

test('沒有股價、沒有匯率、價格太舊、下市都看得出來，不會算成 0', async ({ authedPage: page }) => {
  const [tsmc] = threeHoldings();
  await openPortfolio(page, portfolioOf([
    tsmc,
    holding('2603', '長榮', { currentPrice: 0, estimatedProfit: -90_000, estimatedProfitTwd: -90_000, returnRate: -100, dayChange: undefined, dayChangePercent: undefined, quoteDate: undefined, updatedAt: 0 }),
    holding('AAPL', 'Apple', { market: 'US', currency: 'USD', totalShares: 5, currentPrice: 280, totalCost: 900 }),
    holding('2884', '玉山金', { currentPrice: 22.85, totalCost: 20_000, quoteDate: '2026-12-01' }),
    holding('5555', '老公司', { currentPrice: 10, totalCost: 10_000, quoteDate: '2026-08-03', delisted: true }),
  ]));
  // 只算得出來的：146,550 + 22,850 + 10,000
  await expect(page.getByTestId('total-value')).toHaveText('NT$179,400');
  await expect(page.getByTestId('not-counted')).toContainText('不含 1 檔沒有股價的股票');
  await expect(page.getByTestId('not-counted')).toContainText('不含 1 檔沒有匯率的股票');
  const row = (symbol: string) => page.locator(`[data-stock="${symbol}"]`);
  await expect(row('2603')).toContainText('沒有股價');
  await expect(row('2603')).not.toContainText('90,000');
  await expect(row('AAPL')).toContainText('US$280');
  await expect(row('2884')).toContainText('22.85');
  await expect(row('2884')).toContainText('12/1的價格');
  await expect(row('5555')).toContainText('已下市');

  await row('2603').click();
  const detail = page.getByTestId('stock-detail');
  await expect(detail).toContainText('還沒有股價，算不出市值和損益');
  await expect(detail.getByTestId('sell-now')).toHaveCount(0);
  await row('AAPL').click();
  await expect(detail).toContainText('還沒有 USD 的匯率');
});

test('清單可以排序、反過來，重新打開還記得', async ({ authedPage: page }) => {
  await openPortfolio(page, portfolioOf(threeHoldings()));
  const order = () => page.locator('[data-stock]').evaluateAll((rows) => rows.map((row) => row.getAttribute('data-stock')));
  await expect.poll(order).toEqual(['2603', '2330', 'AAPL']);
  const sortBy = async (name: string) => {
    await page.getByRole('button', { name: /^排序：/ }).click();
    await page.getByRole('menuitemradio', { name: new RegExp(`^${name}`) }).click();
  };
  await sortBy('今天漲跌');
  await expect.poll(order).toEqual(['2330', 'AAPL', '2603']);
  await sortBy('報酬率');
  await expect.poll(order).toEqual(['AAPL', '2330', '2603']);
  await sortBy('報酬率');
  await expect.poll(order).toEqual(['2603', '2330', 'AAPL']);
  await page.reload();
  await expect(page.getByRole('button', { name: '排序：報酬率，由小到大' })).toBeVisible();
  await expect.poll(order).toEqual(['2603', '2330', 'AAPL']);
});

test('個股頁有走勢圖、文字表格和含股利的總報酬', async ({ authedPage: page }, testInfo) => {
  await openPortfolio(page, portfolioOf(threeHoldings()));
  await page.locator('[data-stock="2330"]').click();
  await expect(page).toHaveURL(/stock=fake-2330/);
  const detail = page.getByTestId('stock-detail'), facts = page.getByTestId('stock-facts');
  await expect(detail.getByRole('heading', { name: /台積電/ })).toBeVisible();
  await expect(detail).toContainText('+30,000');
  await expect(facts.locator('div').filter({ hasText: '總報酬（含股利）' })).toContainText('+33,200');
  await expect(facts.locator('div').filter({ hasText: '占全部股票' })).toContainText('39.5%');
  await expect(facts.locator('div').filter({ hasText: '週五賺賠' })).toContainText('+1,800');
  await expect(facts).toContainText('1,465.5');
  await expect(detail.getByTestId('sell-now')).toContainText('146,550');

  const chart = page.getByTestId('price-chart');
  await chart.getByText('1月', { exact: true }).click();
  await expect(chart.getByRole('radio', { name: '1月' })).toBeChecked();
  await expect(chart.locator('svg').first()).toBeVisible();
  await assertNoSeriousA11yViolations(page, testInfo, 'portfolio-detail');

  await page.locator('[data-stock="AAPL"]').click();
  await expect(detail).toContainText('走勢圖目前只有台股');
});

test('股價歷史讀不到時照實說，可以再試一次', async ({ authedPage: page }) => {
  let failing = true;
  await openPortfolio(page, portfolioOf(threeHoldings()), '/api/health');
  await page.route(/\/api\/stocks\/[^/]+\/history/, (route) => failing ? route.fulfill({ status: 503, json: { error: '暫時無法取得' } }) : route.fulfill({ json: { transactions: [], candles: candles() } }));
  await page.goto('/stocks/portfolio?stock=fake-2330');
  const chart = page.getByTestId('price-chart');
  const again = chart.getByRole('button', { name: '再試一次' });
  await expect(again).toBeVisible();
  failing = false;
  await again.click();
  await expect(chart.locator('svg').first()).toBeVisible();
  await expect(again).toHaveCount(0);
});

test('手機點進去是面板，按返回回到清單', async ({ authedPage: page }, testInfo) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await openPortfolio(page, portfolioOf(threeHoldings()));
  const row = page.locator('[data-stock="2330"]');
  await row.click();
  const panel = page.getByRole('dialog', { name: '台積電' });
  await expect(panel.getByTestId('stock-detail')).toContainText('+30,000');
  await expect(panel.getByRole('button', { name: '記買進' })).toBeInViewport();
  await assertNoSeriousA11yViolations(page, testInfo, 'portfolio-panel');
  await page.goBack();
  await expect(panel).toHaveCount(0);
  await expect(page).toHaveURL(/\/stocks\/portfolio$/);
  await expect(row).toBeFocused();

  // 直接打開某一檔的網址：關掉後留在清單，不會整頁重新載入。
  await page.goto('/stocks/portfolio?stock=fake-2330');
  await expect(panel).toBeVisible();
  await page.evaluate(() => { (window as unknown as { stay: boolean }).stay = true; });
  await panel.getByRole('button', { name: '關閉' }).click();
  await expect(panel).toHaveCount(0);
  await expect(page).toHaveURL(/\/stocks\/portfolio$/);
  await expect(row).toBeVisible();
  expect(await page.evaluate(() => (window as unknown as { stay?: boolean }).stay)).toBe(true);
});

test('賣光的收在一起，沒有持股的人看得到怎麼開始', async ({ authedPage: page }) => {
  let answer = portfolioOf([holding('2330', '台積電', { totalShares: 0, totalCost: 0, realizedPL: 5952, realizedPLTwd: 5952 })], { dayChangeTwd: null, dayDate: null });
  await openPortfolio(page, (route: { fulfill: (reply: object) => unknown }) => route.fulfill({ json: answer }));
  await expect(page.getByText('目前沒有持股 1 檔')).toBeVisible();
  await expect(page.locator('[data-stock="2330"]')).toContainText('+5,952');
  await expect(page.getByTestId('total-return').locator('div').filter({ hasText: '總報酬' })).toContainText('+5,952');

  answer = portfolioOf([]);
  await page.reload();
  await expect(page.getByRole('link', { name: '匯入紀錄' })).toHaveAttribute('href', /\/settings\/export/);
  await page.getByRole('button', { name: '記第一筆買進' }).click();
  await expect(page.getByRole('dialog', { name: '記買進' }).getByLabel('股票代號')).toBeVisible();
});

test('三十檔、很長的名稱、很大的字都不會讓畫面左右捲動', async ({ authedPage: page }) => {
  const long = '國泰全球品牌五十證券投資信託基金之特別股息優選不配息收益憑證';
  await openPortfolio(page, portfolioOf(Array.from({ length: 30 }, (_, i) => holding(String(3000 + i), i ? `股票${i}` : long, { currentPrice: 12_345.65, totalShares: 9999 }))));
  for (const [width, size] of [[360, 100], [390, 200], [834, 100], [1200, 100], [1440, 200]] as const) {
    await page.setViewportSize({ width, height: 844 });
    await page.evaluate((value) => { document.documentElement.style.fontSize = `${value}%`; }, size);
    await expect(page.locator('[data-stock]')).toHaveCount(30);
    const crossed = await page.locator('[data-stock="3000"]').evaluate((row) => {
      const main = document.querySelector('main')!;
      const boxes = [...row.querySelectorAll('.ui-money, [class*=text-up], [class*=text-down]')].map((item) => item.getBoundingClientRect()).filter((box) => box.width > 1);
      const overlap = boxes.some((a, i) => boxes.slice(i + 1).some((b) => a.left < b.right - 1 && b.left < a.right - 1 && a.top < b.bottom - 1 && b.top < a.bottom - 1));
      return { overlap, wide: main.scrollWidth - main.clientWidth };
    });
    expect(crossed, `${width}／${size}%`).toEqual({ overlap: false, wide: 0 });
  }
});

test('隱藏金額時，看得到和報讀的都沒有金額；漲跌顏色可以對調', async ({ authedPage: page }) => {
  await openPortfolio(page, portfolioOf(threeHoldings()));
  const up = page.locator('[data-stock="2330"] .text-up').first();
  const red = await up.evaluate((node) => getComputedStyle(node).color);
  await page.evaluate(() => { document.documentElement.dataset.gain = 'green'; });
  expect(await up.evaluate((node) => getComputedStyle(node).color)).not.toBe(red);
  await expect(page.locator('[data-stock="2330"]')).toContainText('+30,000');

  await page.getByRole('button', { name: '隱藏金額' }).first().click();
  await expect(page.getByTestId('total-value')).toContainText('•••••');
  const spoken = await page.locator('main').evaluate((main) => [main.textContent, ...[...main.querySelectorAll('[aria-label],[title]')].map((node) => `${node.getAttribute('aria-label')} ${node.getAttribute('title')}`)].join('\n'));
  expect(spoken).not.toMatch(/371,350|30,000|146,550|30,700/);
});

test('檢視者看得到數字，看不到會被拒絕的動作', async ({ authedPage: page }) => {
  await page.route('**/api/ledgers', async (route) => {
    const response = await route.fetch(), rows = await response.json();
    await route.fulfill({ response, json: rows.map((row: object) => ({ ...row, role: 'viewer', canWrite: false })) });
  });
  await openPortfolio(page, portfolioOf(threeHoldings()));
  await expect(page.getByTestId('total-value')).toHaveText('NT$371,350');
  await page.locator('[data-stock="2330"]').click();
  await expect(page.getByTestId('stock-facts')).toBeVisible();
  for (const name of ['記買進', '記賣出', '更新股價', '加入', '更多動作', '記股利']) await expect(page.getByRole('main').getByRole('button', { name, exact: true })).toHaveCount(0);
  await page.unrouteAll({ behavior: 'ignoreErrors' });
});

test('讀取失敗分得出原因，不會說成沒有持股', async ({ authedPage: page }) => {
  let answer: number | 'offline' | 'page' | 'ok' = 500;
  await openPortfolio(page, (route: { abort: () => unknown; fulfill: (reply: object) => unknown }) => answer === 'offline' ? route.abort() : answer === 'page' ? route.fulfill({ contentType: 'text/html', body: '<h1>代理伺服器</h1>' }) : answer === 'ok' ? route.fulfill({ json: portfolioOf(threeHoldings()) }) : route.fulfill({ status: answer, json: {} }));
  const alert = page.getByRole('main').getByRole('alert'), again = alert.getByRole('button', { name: '再試一次' });
  await expect(alert).toContainText('可能是伺服器暫時沒有回應');
  answer = 'offline';
  await again.click();
  await expect(alert).toContainText('連不上網路');
  answer = 'page';
  await again.click();
  await expect(alert).toBeVisible();
  await expect(page.getByText('記第一筆買進')).toHaveCount(0);
  answer = 'ok';
  await again.click();
  await expect(page.getByTestId('total-value')).toHaveText('NT$371,350');
});

test('更新股價會寫出哪幾檔查不到', async ({ authedPage: page }) => {
  await openPortfolio(page, portfolioOf(threeHoldings()));
  await page.route('**/api/stocks/batch-fetch', (route) => route.fulfill({ json: { results: [{ stockId: 'fake-2330', status: 'ok', currentPrice: 1470.5 }, { stockId: 'fake-2603', status: 'error', currentPrice: null }, { stockId: 'fake-AAPL', status: 'ok', currentPrice: 281 }] } }));
  let sent: unknown;
  await page.route('**/api/stocks/batch-price', (route) => { sent = route.request().postDataJSON(); return route.fulfill({ json: { ok: true } }); });
  await page.getByRole('button', { name: '更新股價' }).click();
  await expect(page.getByText('更新了 2 檔。查不到的保留原本的價格：長榮')).toBeVisible();
  expect(sent).toEqual({ updates: [{ stockId: 'fake-2330', currentPrice: 1470.5 }, { stockId: 'fake-AAPL', currentPrice: 281 }] });
});

test('分布可以看個股、市場、類型，按一檔會打開它', async ({ authedPage: page }) => {
  await openPortfolio(page, portfolioOf([...threeHoldings(), holding('0050', '元大台灣50', { stockType: 'etf', quoteDate: FRIDAY })]));
  const split = page.getByTestId('allocation');
  await split.getByRole('button', { name: /長榮/ }).click();
  await expect(page.getByTestId('stock-detail').getByRole('heading', { name: /長榮/ })).toBeVisible();
  await split.getByText('市場', { exact: true }).click();
  await expect(split).toContainText('美股');
  await split.getByText('類型', { exact: true }).click();
  await expect(split).toContainText('ETF');
});
