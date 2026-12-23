// 股利連帶的合成買進：一起建立、一起修改、會賣超時拒絕、一起刪除。
// 接在 investments 組的最後，使用自己的股票，不影響其他步驟。
// 最後留下兩筆股利（一筆有兩種合成買進，一筆只有再投資），讓資料庫的比對也看得到。
export function withDividendBuys(request) {
  const { headers } = request;
  const steps = [];
  const step = (operation, label, method, path, body, expectStatus, more = {}) => steps.push({
    headers, name: operation + '/div-' + label, method, path, ...(body ? { body } : {}), expectStatus, ...more });
  const dividends = '/api/stock-dividends';
  const trades = '/api/stock-transactions';
  const both = { stockId: '{{divStock}}', date: '2026-04-01', cashDividend: 1000, stockDividendShares: 10, accountId: '{{bank}}',
    note: '股利測試', reinvest: true, reinvestShares: 5, reinvestPrice: 100 };
  const add = (label, body, save) => step('createStockDividend', label, 'POST', dividends, body, 201, { save });
  const short = (action, n) => ({ expect: { '/error': `${action}會造成 2026-05-04 持有量為負 (預期 ${n} 股)` } });

  step('createStock', 'stock', 'POST', '/api/stocks', { market: 'TW', symbol: '2317', name: '股利測試', stockType: 'stock' }, 201, { save: { divStock: '/id' } });
  step('createStockTransaction', 'buy', 'POST', trades, { stockId: '{{divStock}}', type: 'buy', shares: 100, price: 50, date: '2026-03-02' }, 201);
  add('both', both, { divBoth: '/id', divBothStock: '/synthTxId', divBothDrip: '/dripTxId' });
  add('shares', { stockId: '{{divStock}}', date: '2026-04-02', stockDividendShares: 20 }, { divShares: '/id' });
  step('createStockTransaction', 'sell', 'POST', trades, { stockId: '{{divStock}}', type: 'sell', shares: 130, price: 60, date: '2026-05-04' }, 201, { save: { divSell: '/id' } });

  // 原本 135 股，賣掉 130 股。減到 133 股可以，再少就會賣超。
  const target = dividends + '/{{divBoth}}';
  step('updateStockDividend', 'smaller', 'PUT', target, { ...both, stockDividendShares: 8 }, 200);
  step('updateStockDividend', 'short', 'PUT', target, { ...both, stockDividendShares: 0, reinvest: false }, 400, short('此股利變更', -10));
  step('deleteStockDividend', 'short', 'DELETE', dividends + '/{{divShares}}', null, 409, short('刪除此股利', -17));
  step('batchDeleteStockDividends', 'short', 'POST', dividends + '/batch-delete', { ids: ['{{divBoth}}', '{{divShares}}'] }, 409, short('批次刪除', -30));
  step('getStockDividends', 'kept', 'GET', dividends + '?stockId={{divStock}}&sortDir=asc', null, 200, {
    expect: { '/0/id': '{{divBoth}}', '/0/stock_dividend_shares': 8, '/1/stock_dividend_shares': 20 } });
  step('getStockRealized', 'cost', 'GET', '/api/stock-realized?stockId={{divStock}}', null, 200);

  step('deleteStockTransaction', 'sell', 'DELETE', trades + '/{{divSell}}', null, 200);
  step('deleteStockDividend', 'linked', 'DELETE', dividends + '/{{divShares}}', null, 200, {
    expect: { '/ok': true, '/linkedTransactionDeleted': true, '/dripTransactionDeleted': false } });
  add('extra', { ...both, date: '2026-04-03' }, { divExtra: '/id' });
  step('batchDeleteStockDividends', 'linked', 'POST', dividends + '/batch-delete', { ids: ['{{divExtra}}'] }, 200, {
    expect: { '/deleted': 1, '/linkedDeleted': 2 } });
  add('drip', { ...both, date: '2026-04-07', stockDividendShares: 0 }, { divDrip: '/id' });
  return [request, ...steps];
}

// Go 新增股利時，合成買進依序比股利晚一毫秒：先股票股利，再股利再投資（見 dividends.Clock）。
// 先進先出的順序才不會隨機。Node 每寫一筆就再取一次時間，但比對時的時鐘固定不動，三筆會相同。
// 只還原位置剛好的這一種，其他時間差仍然算差異。
export function settleDividendBuys(tables) {
  const dividends = new Map((tables.get('public.stock_dividends')?.rows ?? []).map((row) => [row.id, row]));
  const buys = new Map();
  for (const row of tables.get('public.stock_transactions')?.rows ?? []) {
    if (row.type !== 'buy' || !dividends.has(row.linked_dividend_id)) continue;
    buys.set(row.linked_dividend_id, [...(buys.get(row.linked_dividend_id) ?? []), row]);
  }
  const at = (row) => row.created_at === null ? null : BigInt(row.created_at);
  for (const [id, rows] of buys) {
    const start = at(dividends.get(id));
    const order = ['[SYNTH] 股票股利配發', '[DRIP] 股利再投資'].flatMap((prefix) => rows.filter((row) => row.note?.startsWith(prefix)));
    if (start === null || order.length !== rows.length) continue;
    if (order.every((row, i) => at(row) === start + BigInt(i + 1))) for (const row of order) row.created_at = dividends.get(id).created_at;
  }
}
