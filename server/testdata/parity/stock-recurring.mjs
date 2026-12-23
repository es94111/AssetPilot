// 定期定額真的入帳的步驟，接在 deleteStockRecurring 之後，全部使用共用帳本。
//
// 每個計畫一年一期，起始日在最近一次的 10 月底，所以不論哪一天執行都剛好到期一期。
// 股價由下面的 recurringMarket 回答，不會連到外網。
const now = new Date();
const year = now.getUTCMonth() >= 10 ? now.getUTCFullYear() : now.getUTCFullYear() - 1;
export const first = year + '-10-31';
export const second = year + '-11-01';

const twse = { 2882: '61.5', 2330: '600' };

/** 大盤每天開市，有收盤價的股票每天價格都相同。2883 沒有成交，那一期會跳過。 */
export function recurringMarket(url, respond) {
  switch (url.origin + url.pathname) {
    case 'https://openapi.twse.com.tw/v1/holidaySchedule/holidaySchedule':
      return respond('holidays', [{ Date: '1150101', Name: '中華民國開國紀念日' }]);
    case 'https://www.twse.com.tw/exchangeReport/FMTQIK': {
      const month = url.searchParams.get('date') ?? '';
      return respond('recurring', { stat: 'OK', data: Array.from({ length: 28 }, (_, day) =>
        [Number(month.slice(0, 4)) - 1911 + '/' + month.slice(4, 6) + '/' + String(day + 1).padStart(2, '0')]) });
    }
    case 'https://www.twse.com.tw/exchangeReport/STOCK_DAY': {
      const symbol = url.searchParams.get('stockNo');
      const month = url.searchParams.get('date') ?? '';
      if (twse[symbol]) {
        return respond('recurring', { stat: 'OK', data: Array.from({ length: 28 }, (_, day) =>
          [Number(month.slice(0, 4)) - 1911 + '/' + month.slice(4, 6) + '/' + String(day + 1).padStart(2, '0'), '1', '1', '60', '62', '59', twse[symbol]]) });
      }
      if (symbol === '2883') return respond('recurring', { stat: '很抱歉，沒有符合條件的資料!' });
      return;
    }
    case 'https://www.tpex.org.tw/www/zh-tw/afterTrading/tradingStock':
      return respond('recurring', { stat: 'ok', tables: [{ data: [] }] });
    case 'https://query1.finance.yahoo.com/v8/finance/chart/SPY':
      // 更早的日期是績效比較在問，由 performanceMarket 回答。
      if (Number(url.searchParams.get('period1')) < Date.UTC(year, 9, 1) / 1000) return;
    // falls through
    case 'https://query1.finance.yahoo.com/v8/finance/chart/BRK-B':
      return respond('recurring', { chart: { result: [{ meta: { gmtoffset: 0 }, timestamp: [Number(url.searchParams.get('period1'))], indicators: { quote: [{ close: [480.25] }] } }] } });
  }
}

export function withRecurringTrades(request) {
  const { headers } = request;
  const step = (name, method, path, body, expect, more = {}) => ({
    name: 'processStockRecurring/' + name, method, path, headers, expectStatus: 200,
    ...(body === undefined ? {} : { body }), ...(expect ? { expect } : {}), ...more,
  });
  const stocks = '/api/stocks';
  const plans = '/api/stock-recurring';
  const trades = '/api/stock-transactions';
  const run = (name, generated, skipped) => step(name, 'POST', plans + '/process', {}, { '/generated': generated, '/skipped': skipped });
  const stock = (name, body, stockType) => step(name, 'POST', stocks, body, { '/stockType': stockType }, { expectStatus: 201, save: { [name]: '/id' } });
  const plan = (stockId, amount, startDate = first) => ({ stockId: '{{' + stockId + '}}', amount, frequency: 'yearly', startDate, accountId: '{{bank}}', note: '存股' });
  const add = (name, stockId, amount, day = '-10-31') => step(name, 'POST', plans, plan(stockId, amount, year + day), undefined, { save: { [name]: '/id' } });
  return [
    request,
    stock('dcaTw', { symbol: ' 2882 ', name: '有收盤價' }, 'stock'),
    stock('dcaUs', { market: 'US', symbol: 'brk.b' }, 'stock'),
    stock('dcaNone', { symbol: '2883', stockType: 'etf' }, 'etf'),
    step('duplicate', 'POST', stocks, { symbol: '2882' }, { '/error': '此股票代號已存在' }, { expectStatus: 400 }),
    step('us-price', 'PUT', stocks + '/{{dcaUs}}', { currentPrice: '999' }, { '/ok': true, '/recalculated': 0 }),
    add('planTw', 'dcaTw', 3000),
    // 時鐘固定不動，起始日也相同的計畫在清單裡沒有固定的先後，所以每個計畫的日期都不同。
    add('planUs', 'dcaUs', 1000, '-10-30'),
    add('planSmall', 'stock', 50, '-10-29'),
    add('planNone', 'dcaNone', 3000, '-10-28'),
    step('unknown-account', 'POST', plans, { ...plan('dcaTw', 3000), accountId: 'missing' }, { '/error': '帳戶不存在或無權限' }, { expectStatus: 400 }),
    // 台股整股與美股零股各入帳一筆。買不起一股與沒有成交的都跳過。
    run('first', 2, 2),
    run('retry', 0, 0),
    step('plans', 'GET', plans),
    // 同一天入帳的兩筆沒有固定的先後，所以分開查詢。
    step('trade-tw', 'GET', trades + '?stockId={{dcaTw}}', undefined, { '/0/shares': 48, '/0/price': 61.5 }, { save: { buyTw: '/0/id' } }),
    step('trade-us', 'GET', trades + '?stockId={{dcaUs}}', undefined, { '/0/price': 480.25, '/0/fee': 0 }, { save: { buyUs: '/0/id' } }),
    step('holdings', 'GET', stocks),
    // 今年已經買過，改了起始日也不會再買，新的日子從明年開始。
    step('move', 'PUT', plans + '/{{planTw}}', plan('dcaTw', 3000, second), { '/ok': true }),
    run('moved', 0, 0),
    step('restore', 'PUT', plans + '/{{planTw}}', plan('dcaTw', 3000), { '/ok': true }),
    run('restored', 0, 0),
    step('pause', 'PATCH', plans + '/{{planNone}}/toggle', undefined, { '/isActive': false }),
    run('paused', 0, 0),
    // 改變類型時只重算自動計算的稅，手動填的 7 元不變。
    step('auto-tax', 'POST', trades, { stockId: '{{dcaTw}}', type: 'sell', shares: 40, price: 65, date: year + '-11-03' }, undefined, { expectStatus: 201, save: { sellAuto: '/id' } }),
    step('manual-tax', 'POST', trades, { stockId: '{{dcaTw}}', type: 'sell', shares: 5, price: 65, tax: 7, date: year + '-11-04' }, undefined, { expectStatus: 201, save: { sellManual: '/id' } }),
    step('retype', 'PUT', stocks + '/{{dcaTw}}', { stockType: 'etf' }, { '/recalculated': 1 }),
    step('retyped', 'GET', trades + '?stockId={{dcaTw}}&dateFrom=' + year + '-11-03', undefined, { '/0/tax': 7, '/1/tax': 2 }),
    step('valued', 'GET', stocks),
    // 刪除股票時，它的交易與計畫一起刪除。
    step('delete-us', 'DELETE', stocks + '/{{dcaUs}}', undefined, { '/ok': true }),
    step('delete-none', 'DELETE', stocks + '/{{dcaNone}}', undefined, { '/ok': true }),
    step('left', 'GET', plans),
  ];
}
