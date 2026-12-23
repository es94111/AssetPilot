// 股票交易與股利檔案的匯入、匯出，以及美股績效。接在股利步驟之後，使用自己的股票與 2025 年 3 月的日期。
//
// 匯出只查這個月。其他步驟的交易沒有固定的排序時間，Go 的合成買進又依序各晚一毫秒，匯出檔會不同。
const at = (n) => String(1741000000000 + n);
// 匯出檔裡的識別碼都由匯入檔指定，兩站才會相同。
const id = (n) => 'f11e' + String(n).padStart(28, '0');

/** 美股績效需要的收盤價，2025-03-03 起每天漲 1 元。比較對象 SPY 沒有資料。 */
export function performanceMarket(url, respond) {
  if (url.origin !== 'https://query1.finance.yahoo.com' || !/\/chart\/(TSLA|SPY)$/.test(url.pathname)) return;
  const first = Date.UTC(2025, 2, 3, 14, 30) / 1000;
  const days = url.pathname.endsWith('/TSLA') ? [0, 1, 2, 3, 4, 7, 8, 9, 10, 11] : [];
  return respond('recurring', { chart: { result: [{ meta: { gmtoffset: -18000 }, timestamp: days.map((day) => first + day * 86400),
    indicators: { quote: [{ close: days.map((day) => 200 + day) }] } }] } });
}

export function stockFileSteps(request) {
  const { headers } = request;
  const steps = [];
  const step = (operation, label, method, path, body, expect, more = {}) => steps.push({
    headers, name: operation + '/file-' + label, method, path, ...(body ? { body } : {}), expectStatus: 200, expect, ...more });
  const trades = '/api/stock-transactions';
  const dividends = '/api/stock-dividends';
  const done = (imported, skipped, errors = []) => ({ '': { imported, skipped, errors, warnings: [] } });

  const row = { 日期: '2025-03-03', 市場: 'TW', 股票代號: '3008', 股票名稱: '匯檔測試', 類型: '買進', 股數: '1000', 成交價: '70.5', 手續費: '20', 帳戶: 'bank' };
  const timed = (n) => ({ 'FIFO 排序時間': at(n), 'FIFO 排序識別碼': id(n) });
  const file = [
    { ...row, 日期: '2025-03-10', 類型: '賣出', 股數: '400', 成交價: '80', 備註: '=自動計算稅額', ...timed(3) },
    { ...row, ...timed(1) }, { ...row, ...timed(1) }, // 重複的一列
    { ...row, 日期: '2025/3/4', 股數: '1.5', ...timed(9) }, { ...row, 成交價: '-1', ...timed(9) }, { ...row, 日期: '2025-03-32' },
    { ...row, 類型: '賣出', 成交價: '81', 現股當沖: '是', 帳戶: '' }, { ...row, 備註: '[DRIP] 股利再投資' },
    { ...row, 市場: 'US', 股票代號: 'tsla', 股票名稱: '', 股數: '0.5', 成交價: '199.99', 交易稅: '0', 備註: '小數股', ...timed(2) },
    { ...row, 股票代號: '00878', 股票名稱: '', 成交價: '22', ...timed(4), 'FIFO 排序時間': '' },
    { ...row, 日期: '2025-03-02', 股數: '10', 成交價: '0', 手續費: '0', 備註: '贈股', ...timed(8) }, // 單價寫 0 的買進可以匯入
  ];
  // 錯誤依寫入的順序列出：先日期，再買進優先，最後是排序時間。
  const bad = [
    { row: 6, reason: '成交價必須為有限且正數' }, { row: 9, reason: '股利合成買進請透過股利 CSV 匯入，以保留與股利紀錄的連結' },
    { row: 8, reason: '現股當沖需指定證券帳戶' }, { row: 5, reason: '股數必須為正整數（3008）' }, { row: 7, reason: '日期不存在，或格式不是 YYYY-MM-DD' },
  ];
  step('importStockTransactions', 'mixed', 'POST', trades + '/import', { rows: file }, done(5, 6, bad));
  step('importStockTransactions', 'replay', 'POST', trades + '/import', { rows: file }, done(0, 11, bad));

  const given = { 日期: '2025-03-05', 市場: 'TW', 股票代號: '3008', 現金股利: '1000', 股票股利: '10', 再投資: '是', 再投資股數: '3', 再投資價格: '75', 帳戶: 'bank' };
  // 沒有排序時間的三筆，建立時間由先後決定，見 settleImportedDividends。
  const untimed = [
    { ...given, 日期: '2025-02-04', 備註: '匯檔 1' }, { ...given, 日期: '2025-02-05', 股票股利: '0', 再投資: '否', 備註: '匯檔 2' }, { ...given, 日期: '2025-02-06', 現金股利: '0', 再投資: '', 備註: '匯檔 3' },
    { ...given, 日期: '2025-02-07', 再投資股數: '100' }, { ...given, 日期: '2025-02-07', 帳戶: '' }, { ...given, 日期: '2025-02-07', 現金股利: '', 股票股利: '' },
  ];
  const errors = [
    { row: 5, reason: '再投資金額不可超過現金股利' }, { row: 6, reason: '現金股利 > 0 時必填帳戶' }, { row: 7, reason: '現金股利與股票股利至少填一項（3008 2025-02-07）' },
  ];
  step('importStockDividends', 'untimed', 'POST', dividends + '/import', { rows: untimed }, done(3, 3, errors));
  step('importStockDividends', 'replay', 'POST', dividends + '/import', { rows: untimed }, done(0, 6, errors));
  // 有排序時間的兩筆分開匯入，股利本身的建立時間才會和 Node 相同。
  const restored = [
    { ...given, 備註: '還原', '股票股利 FIFO 排序時間': at(5), '股票股利 FIFO 排序識別碼': id(5), '再投資 FIFO 排序時間': at(6), '再投資 FIFO 排序識別碼': id(6) },
    { ...given, 日期: '2025-03-06', 市場: 'US', 股票代號: 'TSLA', 股票名稱: '特斯拉', 現金股利: '100', 股票股利: '0', 再投資股數: '0.4', 再投資價格: '203', '再投資 FIFO 排序時間': '', '再投資 FIFO 排序識別碼': id(7) },
  ];
  step('importStockDividends', 'timed', 'POST', dividends + '/import', { rows: restored.slice(0, 1) }, done(1, 0));
  step('importStockDividends', 'us', 'POST', dividends + '/import', { rows: restored.slice(1) }, done(1, 0));

  const month = '&dateFrom=2025-03-01&dateTo=2025-03-31';
  for (const sheet of ['csv', 'xlsx']) {
    // 由新到舊。
    step('getStockTransactionsExport', sheet, 'GET', trades + '/export?format=' + sheet + month, null, {
      '/rows/1/0': sheet === 'csv' ? '2025-03-10' : '45726', '/rows/1/6': '賣出', '/rows/1/10': '96', '/rows/1/15': "'=自動計算稅額", '/rows/1/17': id(3),
      '/rows/2/2': 'TSLA', '/rows/2/3': '（未命名）', '/rows/2/7': '0.5', '/rows/3/17': id(1), '/rows/4/4': 'etf',
      '/rows/5/6': '買進', '/rows/5/7': '10', '/rows/5/8': '0', '/rows/5/15': '贈股', '/rows/5/17': id(8),
    }, { sheet });
    step('getStockDividendsExport', sheet, 'GET', dividends + '/export?format=' + sheet + month, null, {
      '/rows/1/2': 'TSLA', '/rows/1/9': '0.4', '/rows/2/2': '3008', '/rows/2/8': '是', '/rows/2/13': id(5), '/rows/2/14': id(6), '/rows/2/16': '還原',
    }, { sheet });
  }
  step('getStockPerformance', 'us', 'GET', '/api/stock-performance?market=US&from=2025-03-04&to=2025-03-14&baseCurrency=TWD', null, {
    '/currency': 'USD', '/summary/startValue': '100.00', '/summary/endValue': '189.90', '/fx/status': 'ok', '/benchmark/reason': 'no-data',
    '/flows/0/kind': 'drip-residual', '/flows/0/amount': '18.80',
  }, { save: { fileStock: '/flows/0/stockId' } });
  return steps;
}

// Go 在同一個交易裡寫入好幾筆股利時，建立時間依檔案的先後各晚一毫秒：股利、它的股票股利、它的再投資，
// 再輪到下一筆（見 dividends.Clock）。比對時的時鐘固定不動，Node 的全部相同。
// 只處理備註是「匯檔 1、2、3…」的股利，而且整串時間都剛好連續才還原，否則全部保留，仍然算差異。
export function settleImportedDividends(tables) {
  const number = (row) => Number(/^匯檔 (\d+)$/.exec(row.note ?? '')?.[1] ?? 0);
  const dividends = (tables.get('public.stock_dividends')?.rows ?? []).filter(number).sort((a, b) => number(a) - number(b));
  const buys = tables.get('public.stock_transactions')?.rows ?? [];
  const chain = dividends.flatMap((dividend) => {
    const own = buys.filter((row) => row.type === 'buy' && row.linked_dividend_id === dividend.id);
    return [dividend, ...['[SYNTH] 股票股利配發', '[DRIP] 股利再投資'].flatMap((prefix) => own.filter((row) => row.note?.startsWith(prefix)))];
  });
  if (!chain.length || chain.some((row) => row.created_at === null)) return;
  const start = chain[0].created_at;
  if (chain.every((row, i) => BigInt(row.created_at) === BigInt(start) + BigInt(i))) for (const row of chain) row.created_at = start;
}
