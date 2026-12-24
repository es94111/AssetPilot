// 賣出的證券交易稅：一般、當沖與債券 ETF 停徵。Node 與 Go 共用同一份案例。
import { cross, lib, pick, save } from '../cases-kit.mjs';

const { DEFAULT_STOCK_SETTINGS, calcStockTaxForTrade } = await lib('stockHelpers');
const symbols = ['00679B', '00937B', '00687C', '00980D', '0050', '00980A', '00980T', '00625K', '00680L', '00681R', '2330', '2881C', '03001C', '030001', '03001B', 'B', '', 'BRK.B', '00679b'];
const dates = ['2016-12-31', '2017-01-01', '2026-02-29', '2026-12-31', '2027-01-01', '2028-02-29', '2036-12-31', '2037-01-01', '', '20260101'];
const trades = [[10000, 30], [1, 0.01], [1000, 500], ['0.5', '33.33'], [0, 30]];
save('stock-sale-tax', cross(['etf', 'stock', 'warrant', ''], symbols, dates, ['TW', 'US'], [false, true], [0, 1]).map(([type, symbol, date, market, dayTrade, sellTaxMin]) => {
  const [shares, price] = pick(trades);
  const settings = { ...DEFAULT_STOCK_SETTINGS, sellTaxMin };
  return { type, symbol, date, market, dayTrade, settings, trade: [shares, price], out: calcStockTaxForTrade(shares, price, type, settings, market, dayTrade, date, symbol) };
}));
