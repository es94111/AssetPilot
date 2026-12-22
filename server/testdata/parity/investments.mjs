import assert from 'node:assert/strict';

// STK-04: the normal November purchase masks a temporary October shortfall.
// The later batch-buy deletion must still succeed after the rejected batch.
export function withStockDeletionChecks(request) {
  const { headers, path } = request;
  const trade = { ...request.body, shares: 100 };
  const conflict = { headers, expectStatus: 400, expect: { '/error': '刪除會造成 2026-10-13 持有量為負' } };
  return [
    request,
    { ...request, name: 'createStockTransaction/stk04-buy', body: { ...trade, date: '2026-10-12' },
      save: { stk04Buy: '/id' } },
    { ...request, name: 'createStockTransaction/stk04-sell', body: { ...trade, type: 'sell', date: '2026-10-13' },
      save: { stk04Sell: '/id' } },
    { ...conflict, name: 'deleteStockTransaction/stk04-single', method: 'DELETE', path: path + '/{{stk04Buy}}' },
    { ...conflict, name: 'batchDeleteStockTransactions/stk04-mixed', method: 'POST', path: path + '/batch-delete',
      body: { ids: ['batch-buy', '{{stk04Buy}}'] } },
    { headers, name: 'batchDeleteStockTransactions/stk04-pair', method: 'POST', path: path + '/batch-delete',
      body: { ids: ['{{stk04Buy}}', '{{stk04Sell}}'] }, expectStatus: 200, expect: { '/deleted': 2 } },
  ];
}

// Ten shares held throughout the period. The last close before it starts is 40.
export function withPerformanceExports(request) {
  const expect = {
    '/rows/0/0': '區段', '/rows/0/5': '數值',
    '/rows/1/1': '開始日期', '/rows/1/2': '2026-01-12', '/rows/2/1': '結束日期', '/rows/2/2': '2026-01-15',
    '/rows/4/6': 'TW', '/rows/5/6': 'TWD', '/rows/6/6': 'TWD',
    '/rows/7/1': '期初市值', '/rows/7/5': '400', '/rows/8/1': '期末市值', '/rows/8/5': '440',
    '/rows/12/1': '總損益', '/rows/12/5': '40', '/rows/19/1': 'Benchmark (0050)', '/rows/19/5': '0.03333333',
  };
  return [request, ...['csv', 'xlsx'].map((sheet) => ({
    ...request, name: 'getStockPerformance/' + sheet, path: request.path + '&format=' + sheet, sheet,
    expect: sheet === 'csv' ? expect : {
      ...expect, '/types/1/2': 'text', '/types/7/5': 'number', '/types/8/5': 'number',
      '/types/12/5': 'number', '/types/19/5': 'number',
      '/display/7/5': '400.00', '/display/8/5': '440.00', '/display/12/5': '40.00', '/display/19/5': '0.03333333',
    },
  }))];
}

// Comparing snapshots alone cannot detect an audit missing on both sides.
export function verifyPerformanceAudits(rows) {
  const exports = rows.filter((row) => row.action === 'export_stock_performance');
  const formats = exports.map(({ result, metadata }) => {
    assert.equal(result, 'success');
    const data = JSON.parse(metadata);
    assert.equal(data.rows, 22); // Excludes the header.
    assert.equal(data.dateFrom, '2026-01-12');
    assert.equal(data.dateTo, '2026-01-15');
    if (data.format === 'csv') assert.ok(Number.isSafeInteger(data.byteSize) && data.byteSize > 0);
    if (data.format === 'xlsx') assert.match(data.filename, /^stock-performance-TW-\d{8}\.xlsx$/);
    return data.format;
  });
  assert.deepEqual(formats.sort(), ['csv', 'xlsx']);
}

// No live quote provider. Process only after the synthetic recurring order is paused.
export function investments(group, read, write) {
  const bad = (body) => ({ body, status: 400 });
  const wrongLedger = (path) => ({ path: path + '?ledgerId=other', status: 400 });
  // Export the cloned seed before mutations. CSV and Excel run as separate HTTP
  // requests but represent one OpenAPI success case for the same operation.
  for (const [operation, resource, expect] of [
    ['getAccountsExport', 'accounts', { '/rows/0/0': '帳戶名稱', '/rows/1/4': 'TWD' }],
    ['getCategoriesExport', 'categories', { '/rows/0/1': '分類名稱', '/rows/1/1': '匯出,測試' }],
    ['getTransactionsExport', 'transactions', { '/rows/0/3': '金額', '/rows/1/3': '100', '/rows/3/4': 'TWD' }],
    ['getStockTransactionsExport', 'stock-transactions', { '/rows/0/7': '股數', '/rows/1/7': '10' }],
    ['getStockDividendsExport', 'stock-dividends', { '/rows/0/6': '現金股利', '/rows/1/6': '25' }],
  ]) {
    const path = '/api/' + resource + '/export';
    group(operation, 'GET', path + '?format=csv', {
      ...read, invalid: wrongLedger(path), sheet: 'csv', workbook: true, expect,
    });
  }
  group('exportReportsCsv', 'GET', '/api/reports/export?from=2026-11-01&to=2026-11-30&type=expense', {
    ...read, sheet: 'csv', expect: { '/rows/0/5': '金額', '/rows/1/5': '300', '/rows/1/6': 'TWD' },
    invalid: { path: '/api/reports/export?baseCurrency=invalid', status: 400 },
  });
  group('searchTwseStock', 'GET', '/api/twse/search?q=2881', {
    ...read, invalid: { path: '/api/twse/search?q=123456789012345678901', status: 400 },
    expect: { '/0/symbol': '2881', '/0/closingPrice': 42.75 },
  });
  group('getTwseStock', 'GET', '/api/twse/stock/9999', {
    ...read, invalid: { path: '/api/twse/stock/!', status: 400 }, expect: { '/found': true, '/name': '合成櫃買', '/closingPrice': 80 },
  });
  group('getStocksQuote', 'GET', '/api/stocks/quote?market=TW&symbol=2881', {
    ...read, invalid: { path: '/api/stocks/quote?symbol=!', status: 400 }, expect: { '/currentPrice': 43.25, '/status': 'ok' },
  });
  group('createStocksBatchFetch', 'POST', '/api/stocks/batch-fetch', {
    ...write, body: { stockIds: ['batch-stock'] }, invalid: wrongLedger('/api/stocks/batch-fetch'),
    expect: { '/results/0/stockId': 'batch-stock', '/results/0/currentPrice': 43.25 }, timestamps: ['/results/0/fetchedAt'],
  });
  const range = 'from=2026-01-12&to=2026-01-15';
  group('getStockPriceHistory', 'GET', '/api/stocks/batch-stock/history?' + range, {
    ...read, invalid: { path: '/api/stocks/batch-stock/history?from=bad', status: 400 },
    expect: { '/symbol': '2881', '/candles/0/date': '2026-01-12', '/candles/3/close': 44 },
  });
  group('getStockPerformance', 'GET', '/api/stock-performance?market=TW&' + range, {
    ...read, invalid: { path: '/api/stock-performance?format=bad', status: 400 },
    expect: {
      '/market': 'TW', '/currency': 'TWD', '/missingPrices': [], '/benchmark/meta/symbol': '0050',
      '/summary/startValue': '400.00', '/summary/endValue': '440.00', '/summary/totalGain': '40.00',
    },
  });
  group('updateStockSettings', 'PUT', '/api/stock-settings', {
    ...write, body: { feeDiscount: 0.6 }, invalid: bad({ feeDiscount: 2 }), expect: { '/feeDiscount': 0.6 },
  });
  // Updating personal preferences is unsupported on the shared ledger. All rate data stays shared.
  group('updateExchangeRateSettings', 'PUT', '/api/exchange-rates/settings', {
    ...write, shared: false, body: { autoUpdate: false }, expect: { '/settings/autoUpdate': false },
    invalid: { invalidSession: true, status: 401 },
  });
  const fx = '/api/exchange-rates';
  const usd = { currency: 'USD', rateToTwd: 32.5 };
  group('setExchangeRates', 'PUT', fx, {
    ...write, body: { rates: [usd] }, invalid: bad({ rates: [usd, usd] }),
    expect: { '/rates/0/currency': 'TWD', '/rates/1/rateToTwd': 32.5 },
  });
  group('getExchangeRates', 'GET', fx, {
    ...read, invalid: wrongLedger(fx), expect: { '/settings/sharedLedger': true, '/rates/1/currency': 'USD' },
  });
  const rate = { '/currency': 'USD', '/rateToTwd': 31.25, '/isManual': true };
  group('updateExchangeRatesCurrency', 'PUT', fx + '/USD', {
    ...write, body: { rateToTwd: 31.25 }, invalid: bad({ rateToTwd: -1 }), expect: rate, timestamps: ['/updatedAt'],
  });
  group('getExchangeRatesCurrency', 'GET', fx + '/USD', {
    ...read, invalid: { path: fx + '/JPY', status: 404 }, expect: rate, timestamps: ['/updatedAt'],
  });
  group('deleteExchangeRatesCurrency', 'DELETE', fx + '/USD', {
    ...write, invalid: { path: fx + '/TWD', status: 400 }, expect: { '/ok': true },
  });
  group('refreshExchangeRates', 'POST', fx + '/refresh', {
    ...write, body: { currencies: ['USD'] }, invalid: wrongLedger(fx + '/refresh'),
    timestamps: ['/updatedAt'], expect: { '/rates/1/currency': 'USD', '/rates/1/rateToTwd': 32 },
  });
  const profiles = '/api/reconciliation/profiles';
  const profile = { columns: { date: '日期', amount: '金額', description: '摘要' } };
  group('createReconciliationProfiles', 'POST', profiles, {
    ...write, body: { name: '銀行對帳', profile }, status: 201, invalid: bad({ name: '銀行對帳' }),
    save: { mapping: '/profile/id' }, timestamps: ['/profile/createdAt', '/profile/updatedAt'],
  });
  const statement = { format: 'csv', accountId: '{{bank}}', profileId: '{{mapping}}', filename: 'statement.csv',
    content: '日期,金額,摘要\n2026/09/21,-125,交通費', dateWindowDays: 0 };
  group('createReconciliationImport', 'POST', '/api/reconciliation/import', {
    ...write, body: statement, invalid: bad({ ...statement, content: statement.content + '\n2026/09/21,bad,錯誤' }),
    save: { statement: '/sessionId' }, expect: { '/statementTotal': 1, '/ledgerTotal': 0, '/counts/statement_only': 1 },
  });
  group('getReconciliationSessionsSessionid', 'GET', '/api/reconciliation/sessions/{{statement}}', {
    ...read, invalid: { path: '/api/reconciliation/sessions/missing', status: 404 },
    timestamps: ['/session/createdAt'], save: { difference: '/items/0/id' },
    expect: { '/session/id': '{{statement}}', '/items/0/kind': 'statement_only', '/items/0/statementAmount': 125 },
  });
  group('deleteReconciliationProfiles', 'DELETE', profiles + '?id={{mapping}}', {
    ...write, invalid: { path: profiles + '?id=missing', status: 404 }, expect: { '/ok': true },
  });
  const stock = { market: 'TW', symbol: '2330', name: '合成持股', stockType: 'stock' };
  group('createStock', 'POST', '/api/stocks', {
    ...write, body: stock, invalid: bad({ ...stock, symbol: '***' }), status: 201, save: { stock: '/id' },
    expect: { '/market': 'TW', '/currency': 'TWD', '/stockType': 'stock' },
  });
  group('updateStock', 'PUT', '/api/stocks/{{stock}}', {
    ...write, body: { name: '持股改名', currentPrice: 88 }, invalid: bad({ currentPrice: -1 }), expect: { '/ok': true },
  });
  const stockId = '{{stock}}';
  group('batchUpdateStockPrice', 'POST', '/api/stocks/batch-price', {
    ...write, body: { updates: [{ stockId, currentPrice: 92 }] }, invalid: bad({ updates: 'bad' }), expect: { '/updated': 1 },
  });
  const buy = { stockId, type: 'buy', shares: 100, price: 91, fee: 20, tax: 0, date: '2026-11-10' };
  group('createStockTransaction', 'POST', '/api/stock-transactions', {
    ...write, body: buy, invalid: bad({ ...buy, shares: 0 }), status: 201, save: { buy: '/id' },
  });
  group('updateStockTransaction', 'PUT', '/api/stock-transactions/{{buy}}', {
    ...write, body: { ...buy, shares: 120 }, invalid: bad({ ...buy, date: 'bad' }), expect: { '/ok': true },
  });
  const dividend = { stockId, date: '2026-11-15', cashDividend: 100, accountId: '{{bank}}', stockDividendShares: 0 };
  group('createStockDividend', 'POST', '/api/stock-dividends', {
    ...write, body: dividend, invalid: bad({ ...dividend, cashDividend: -1 }), status: 201, save: { dividend: '/id' },
  });
  group('updateStockDividend', 'PUT', '/api/stock-dividends/{{dividend}}', {
    ...write, body: { ...dividend, cashDividend: 120 }, invalid: bad({ ...dividend, date: 'bad' }),
  });
  group('deleteStockDividend', 'DELETE', '/api/stock-dividends/{{dividend}}', {
    ...write, invalid: { path: '/api/stock-dividends/missing', status: 404 }, expect: { '/ok': true },
  });
  group('deleteStockTransaction', 'DELETE', '/api/stock-transactions/{{buy}}', {
    ...write, invalid: { path: '/api/stock-transactions/missing', status: 200 }, expect: { '/ok': true },
  });
  const recurring = { stockId, frequency: 'monthly', amount: 3000, startDate: '2030-01-31' };
  group('createStockRecurring', 'POST', '/api/stock-recurring', {
    ...write, body: recurring, invalid: bad({ ...recurring, frequency: 'never' }), save: { order: '/id' },
  });
  group('updateStockRecurring', 'PUT', '/api/stock-recurring/{{order}}', {
    ...write, body: { ...recurring, amount: 3500 }, invalid: bad({ ...recurring, amount: 0 }), expect: { '/ok': true },
  });
  group('toggleStockRecurring', 'PATCH', '/api/stock-recurring/{{order}}/toggle', {
    ...write, invalid: { path: '/api/stock-recurring/missing/toggle', status: 404 }, expect: { '/isActive': false },
  });
  group('processStockRecurring', 'POST', '/api/stock-recurring/process', {
    ...write, body: {}, invalid: wrongLedger('/api/stock-recurring/process'),
    expect: { '/generated': 0, '/skipped': 0, '/postponed': 0 },
  });
  group('deleteStockRecurring', 'DELETE', '/api/stock-recurring/{{order}}', {
    ...write, invalid: { path: '/api/stock-recurring/missing', status: 200 }, expect: { '/ok': true },
  });
  group('deleteStock', 'DELETE', '/api/stocks/{{stock}}', {
    ...write, invalid: { path: '/api/stocks/missing', status: 404 }, expect: { '/ok': true },
  });
  for (const [operation, path, id] of [
    ['batchDeleteStockDividends', '/api/stock-dividends/batch-delete', 'batch-dividend'],
    ['batchDeleteStockTransactions', '/api/stock-transactions/batch-delete', 'batch-buy'],
  ]) {
    group(operation, 'POST', path, {
      ...write, body: { ids: [id] }, invalid: bad({ ids: [] }), expect: { '/deleted': 1 },
    });
  }
  group('cleanupStocks', 'POST', '/api/stocks/cleanup', {
    ...write, body: {}, invalid: wrongLedger('/api/stocks/cleanup'), expect: { '/deleted': 1 },
  });
  for (const [operation, path, row] of [
    ['importStockTransactions', '/api/stock-transactions/import',
      { date: '2026-03-20', type: 'buy', shares: '50', price: '70', fee: '1', tax: '0' }],
    ['importStockDividends', '/api/stock-dividends/import',
      { date: '2026-06-11', cashDividend: '12', stockDividend: '0', accountName: 'bank' }],
  ]) {
    group(operation, 'POST', path, {
      ...write, body: { rows: [{ ...stock, ...row }] }, invalid: bad({ rows: [] }),
      expect: { '/imported': 1, '/skipped': 0 },
    });
  }
  group('syncStockDividends', 'POST', '/api/stock-dividends/sync?year=2026', {
    ...write, body: {}, invalid: { path: '/api/stock-dividends/sync?year=2000', status: 400 },
    expect: { '/synced': 1, '/skipped': 0, '/errors': [] },
  });
}
