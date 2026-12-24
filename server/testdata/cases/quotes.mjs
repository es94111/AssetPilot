// 證交所、櫃買、Yahoo 與匯率服務的回應解析。對外連線換成假的 fetch，資料庫換成只記錄參數的替身。
import { attempt, int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

console.warn = console.error = () => {};
let now = 1_798_000_000_000;
Date.now = () => now;
let replies = [];
globalThis.fetch = async () => new Response(JSON.stringify(replies.shift() ?? null));

/** 拿掉或換掉部分欄位，模擬對方少給欄位或格式改變。 */
const odd = [undefined, null, '', '-', '--', '---', 0, 12.5, 'abc', ' 12 ', '1,234.50', '.5', '5.', '-3', '1e3', '+7', '0'];
const damage = (value, chance = 0.12) => (rnd() < chance ? pick(odd) : value);
const money = () => pick([(rnd() * 2000).toFixed(2), int(1, 5000).toLocaleString('en-US') + '.00', String(int(1, 99)), '--', '0.00']);
const two = (n) => String(n).padStart(2, '0');

/** 幫日成交資訊加上欄位名稱，並改變欄位順序。不用亂數，其他案例才不會跟著改變。 */
const withFields = (table, names, i) => {
  const rows = (change) => (Array.isArray(table.data) ? table.data.map((row) => (Array.isArray(row) ? change(row) : row)) : table.data);
  return [
    () => ({ ...table, fields: names }),
    () => ({ ...table, fields: ['序號', ...names], data: rows((row) => ['1', ...row]) }),
    () => ({ ...table, fields: [...names].reverse(), data: rows((row) => names.map((_, n) => row[n]).reverse()) }),
    () => ({ ...table, fields: names.filter((name) => !name.startsWith('收盤')) }),
    () => ({ ...table, fields: [null, {}, 'x', []][i % 4] }),
  ][i % 5]();
};
const twseFields = ['日期', '成交股數', '成交金額', '開盤價', '最高價', '最低價', '收盤價', '漲跌價差', '成交筆數'];
const tpexFields = ['日 期', '成交張數', '成交仟元', '開盤', '最高', '最低', '收盤', '漲跌', '筆數'];

const twse = await lib('twseFetchNext');
const realtime = [];
for (let i = 0; i < 2500; i++) {
  now += 60_000;
  const symbol = pick(['2330', '0050', '6488', '00878B', '1101']) + (i % 5 ? '' : 'x');
  const info = () => ({
    c: rnd() < 0.8 ? symbol : pick([undefined, '', '9999', 2330]), n: damage(pick(['台積電', '元大台灣50', 'ＫＹ測試'])),
    z: pick([money(), money(), '-', undefined, '', null, 0]), y: damage(money()),
    d: pick(['20260112', '20261223', '1150112', '', undefined, 20260112, '２０２６０１１２']), t: damage(pick(['13:30:00', '09:05:01', '9:1'])),
  });
  const body = () => pick([{ msgArray: [info()] }, { msgArray: [info(), info()] }, { msgArray: [info()] }, { msgArray: [] }, {}, null, { msgArray: [null] }, []]);
  const payloads = [body(), body()];
  replies = [...payloads];
  realtime.push({ symbol, now, payloads, out: await twse.fetchTwseRealtime(symbol) });
}
save('quotes-realtime', realtime);

const rocRow = (y, m, d) => [
  pick([`${y}/${two(m)}/${two(d)}`, `${y}/${two(m)}/${two(d)}`, `${y}/${two(m)}/${two(d)}`, `${y}/${m}`, 'abc', '']),
  '1,234,567', '98,765,432', damage(money(), 0.05), damage(money(), 0.05), damage(money(), 0.05), damage(money(), 0.05), '+1.00', '999',
];
const titles = ['115年01月 2330 台積電 各日成交資訊', '115年01月 台積電 月份成交', '99年12月 元大 月份', '合成　持股　月份資料', '\n月份', '', undefined, null, 5, 'x\u2028y 月份', '115年01月  甲 乙   月份'];
const daily = [];
for (let i = 0; i < 3000; i++) {
  now += 600_000;
  const [symbol, y, m, d] = ['S' + i, pick([99, 114, 115]), int(1, 12), int(1, 28)];
  const ymd = `${y + 1911}${two(m)}${two(d)}`;
  const rows = pick([[], series(int(1, 5), (n) => rocRow(y, m, Math.max(1, d - 2 + n))), series(2, (n) => rocRow(y, m, d + n)), undefined, {}, [null], [[]]]);
  const market = pick(['twse', 'tpex']);
  const payload = market === 'twse'
    ? pick([{ stat: 'OK', title: pick(titles), data: rows }, { stat: 'OK', title: pick(titles), data: rows }, { stat: 'OK', data: rows }, { stat: '很抱歉，沒有符合條件的資料!' }, null])
    : pick([{ stkName: pick(['合成櫃買', '', undefined, null]), aaData: rows }, { stkName: '櫃買', aaData: rows }, {}, null]);
  replies = [payload];
  daily.push({ market, symbol, ymd, payload, out: await (market === 'twse' ? twse.fetchTwseStockDay : twse.fetchTpexStockDay)(symbol, ymd) });
}
for (const [i, c] of daily.filter((c) => c.market === 'twse' && c.payload?.data).slice(0, 600).entries()) {
  now += 600_000;
  const payload = withFields(c.payload, twseFields, i);
  replies = [payload];
  daily.push({ ...c, symbol: 'F' + i, payload, out: await twse.fetchTwseStockDay('F' + i, c.ymd) });
}
save('quotes-daily', daily);

save('quotes-type', series(3000, () => {
  const symbol = pick(['', ' ', '\u3000']) + series(int(0, 9), () => pick([...'0000123456789ABZz.'])).join('') + pick(['', '', ' ']);
  const fixed = pick(['0050', '00878', '006208', '00679B', '2330', '030001', '03001P', '12345678', '1234567', 'AAPL', '00', '0012345']);
  const value = rnd() < 0.5 ? symbol : fixed;
  return { symbol: value, type: twse.inferStockType(value) };
}));

const history = await lib('stockHistory');
const parseHistory = (market, payload) => (market === 'twse' ? history.parseTwseHistoryResponse(payload) : history.parseTpexHistoryResponse(payload));
const months = series(3000, () => {
  const row = () => {
    const [y, m, d] = [pick([99, 114, 115, 113, 5]), int(0, 13), int(0, 31)];
    const cells = [
      pick([`${y}/${two(m)}/${two(d)}`, ` ${y}/${m}/${d} `, `${y}/${two(m)}/${two(d)}`, `${y}-${m}-${d}`, '', null, 115]), damage(int(0, 9e6).toLocaleString('en-US')), '1',
      damage(money(), 0.05), damage(money(), 0.05), damage(money(), 0.05), damage(money(), 0.05), 'x',
    ];
    return rnd() < 0.05 ? pick([null, 'row', cells.slice(0, 6), {}]) : cells;
  };
  const rows = () => pick([series(int(0, 5), row), series(int(1, 5), row), undefined, null, 'abc', {}]);
  const market = pick(['twse', 'tpex']);
  const payload = market === 'twse'
    ? pick([{ stat: 'OK', data: rows() }, { stat: 'OK', data: rows() }, { stat: 'NO DATA', data: rows() }, { data: rows() }, null, 'x', []])
    : pick([{ stat: 'ok', tables: [{ data: rows() }, { data: rows() }] }, { stat: 'ok', tables: [{ data: rows() }] }, { stat: 'OK', tables: [] }, { stat: 'ok', tables: {} }, { stat: 'ok', tables: [null, {}] }, null]);
  return { market, payload, out: parseHistory(market, payload) };
});
save('quotes-history', months.concat(months.filter((c) => c.out.length > 0).slice(0, 800).map(({ market, payload }, i) => {
  const changed = market === 'twse' ? withFields(payload, twseFields, i) : { ...payload, tables: payload.tables.map((table) => withFields(table, tpexFields, i)) };
  return { market, payload: changed, out: parseHistory(market, changed) };
})));

const yahoo = await lib('usStockFetch');
const usSymbols = ['AAPL', 'BRK.B', 'brk-b', ' msft ', 'VOO', '', 'aß'];
save('quotes-yahoo-chart', series(3000, () => {
  const symbol = pick(usSymbols);
  const start = pick([1_754_000_000, 1_767_000_000, 1_790_000_000, 946_684_800]) + int(0, 86_400);
  const size = int(0, 6);
  const price = () => pick([rnd() * 900, rnd() * 900, int(1, 900), null, 0, -1, String(int(1, 99)), 'abc']);
  const dividends = Object.fromEntries(series(int(0, 4), () => {
    const at = start + pick([0, 3600, 7200, int(0, 90) * 86_400]);
    return [String(at), { date: damage(at, 0.08), amount: pick([rnd(), 0.25, 0, null, '0.5', -1]) }];
  }));
  const result = {
    meta: pick([undefined, null, {}, {
      symbol: damage(symbol), regularMarketPrice: price(), previousClose: price(), regularMarketTime: damage(start), longName: damage('Apple Inc.', 0.3),
      shortName: damage('Apple', 0.3), gmtoffset: pick([-18000, -14400, 28800, undefined, null, 'x']),
    }]),
    timestamp: pick([series(size, (i) => damage(start + i * pick([86_400, 3600]), 0.04)), undefined, null, []]),
    indicators: pick([{ quote: [{ close: series(int(0, 7), price) }] }, { quote: [{ close: series(size, price) }] }, { quote: [] }, undefined, null]),
    events: pick([{ dividends }, { dividends }, { dividends: Object.values(dividends) }, {}, undefined, { dividends: 'x' }]),
  };
  const payload = pick([...Array(8).fill({ chart: { result: [result] } }), { chart: { result: null } }, { chart: { result: [] } }, null, {}]);
  return {
    symbol, payload, quote: yahoo.parseYahooChartQuote(payload, symbol), close: yahoo.parseYahooHistoricalClose(payload),
    series: yahoo.parseYahooCloseSeries(payload), dividends: yahoo.parseYahooDividendEvents(payload),
  };
}));
save('quotes-yahoo-search', series(2500, () => {
  const symbol = pick(usSymbols);
  const quote = () => ({
    symbol: pick([symbol, symbol.toLowerCase(), 'BRK-B', 'MSFT', undefined, '', null]), quoteType: pick(['EQUITY', 'ETF', 'etf', undefined, null]),
    longname: pick(['長名稱', undefined, '']), longName: pick(['Long', undefined]), shortname: pick(['short', undefined, null]), shortName: pick(['Short', undefined]),
  });
  const payload = pick([{ quotes: series(int(0, 4), quote) }, { quotes: series(int(1, 4), quote) }, { quotes: [null, quote()] }, { quotes: 'x' }, {}, null]);
  return { symbol, payload, out: yahoo.parseYahooSearchResult(payload, symbol) };
}));

// 對方回傳 HTML 或純文字時的錯誤文字會出現在回應裡。
const texts = ['<!DOCTYPE html><html><body>維護中</body></html>', '<html>', 'Too many requests', '抱歉，系統忙碌中，請稍後再試一次，謝謝您的耐心等候', '忙', '', '   ', '\ufeff', '&', '*************'];
const errors = [];
for (let i = 0; i < 2000; i++) {
  const text = ' '.repeat(int(0, 14)) + pick(texts) + pick(['', '', ' '.repeat(int(0, 12)), '\n尾端']);
  errors.push({ text, message: await new Response(text).json().then(() => '', (e) => e.message) });
}
save('upstream-errors', errors);

// 匯率服務給的是 1 元台幣等於多少外幣，這裡核對反過來的匯率。
let written = [];
globalThis.__assetPilotDb = {
  run: (sql, params) => written.push(params),
  prepare: () => ({ bind() {}, step: () => false, getAsObject: () => ({}), free() {} }),
};
const helpers = await lib('exchangeRateHelpers');
const fx = [];
const rates = [0, -1, null, true, '', '0.03125', '-1', 'abc', ' 0.5', '1e-3', 1, 3, 7, 0.03125, 0.21, 1e-9, 1e9, 1e10, 2e8, 1e21, 0.000123456789];
for (let i = 0; i < 3000; i++) {
  now += 3_600_000;
  written = [];
  const rate = i < rates.length ? rates[i] : rnd() * 10 ** int(-6, 9);
  replies = [{ result: 'success', conversion_rates: { TWD: 1, USD: rate } }];
  const result = await helpers.syncExchangeRatesFromGlobalAPI('u', ['USD']).then((out) => ({ out }), (e) => attempt(() => { throw e; }));
  fx.push({ rate, error: result.error ?? '', out: result.out?.updatedRates[0]?.rateToTwd ?? '' });
}
save('fx-inverse', fx);
