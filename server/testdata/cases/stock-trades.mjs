// 股票設定、費用、當沖標記、股利再投資與匯入用的交易雜湊。先進先出、整筆費稅另有 fifo 與 fees-tax。
import { attempt, cross, int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const stocks = await lib('stockHelpers');
const markets = ['TW', 'US', 'us', ' Us\n', 'tw', '', 'JP', '\ufeffus', '\u0085US'];
const dates = ['2017-04-27', '2017-04-28', '2020-02-29', '2021-02-29', '2026-01-01', '2026-02-31', '2027-12-31', '2028-01-01', '20260101', '', '2026-1-1', '2026-01-01 '];
const types = ['stock', 'etf', 'warrant', '', 'other'];

const input = [undefined, null, '', ' ', 0, -0, -1, 1, 0.5, 0.02, 0.0200001, '0.001425', ' 0.003 ', 'abc', '1e-3', '0x1', true, false, 20, 20.5, -0.4, -0.5, 99.5, 100, 100.5, 1000, 1000.4, 1000.5, '1e400', {}];
const fields = ['feeRate', 'feeDiscount', 'feeMinLot', 'feeMinOdd', 'sellTaxRateStock', 'sellTaxRateEtf', 'sellTaxRateWarrant', 'sellTaxMin'];
const current = () => ({
  feeRate: pick([0.001425, 0.02, 0.0001]), feeDiscount: pick([1, 0.28, 0.6]), feeMinLot: pick([0, 1, 20]), feeMinOdd: pick([0, 1, 7]),
  sellTaxRateStock: pick([0.003, 0, 0.0123]), sellTaxRateEtf: pick([0.001, 0.002]), sellTaxRateWarrant: pick([0.001, 0.004]), sellTaxMin: pick([0, 1, 3]),
});
save('stock-settings', [
  ...cross(fields, input).map(([name, value]) => ({ body: { [name]: value }, current: stocks.DEFAULT_STOCK_SETTINGS })),
  ...series(2500, () => {
    const body = {};
    for (const name of fields) if (rnd() < 0.4) body[name] = rnd() < 0.7 ? current()[name] : pick(input);
    return { body, current: current() };
  }),
].map((c) => ({ ...c, ...attempt(() => stocks.normalizeStockSettingsInput(JSON.parse(JSON.stringify(c.body)), c.current)) })));

const amounts = [0, -5, 0.01, 0.1, 13999.999999999998, 14035, 14036, 14035.087719298246, 100000, 666.6666666666667, 1e15, 1e21, 9007199254740991, 1.5e300, 5e-324];
save('stock-charges', series(6000, () => {
  const settings = current();
  const c = {
    settings, amount: pick([pick(amounts), rnd() * 10 ** int(0, 9), int(1, 5000) * pick([10, 23.45, 587])]), shares: pick([0, 1, 999, 999.9999999, 1000, 1001, rnd() * 2000]),
    type: pick(types), market: pick(markets), dayTrade: rnd() < 0.5, date: pick(dates),
    raw: [pick([1, 999, 1000, 0.1, '1000', '3', '999.99999999999999999999', '1_000', '0x10', '', ' 10 ', 'abc', true, null, 12345678901234567890]),
      pick([0.07, 10.1, 587, '666.6666666666666', '666.6666666666667', '7017.543859649123', '1e3', '.5', '5.', '', ' 5', 'x', false, 1e-7, 1e18])],
  };
  return {
    ...c,
    fee: stocks.calcStockFee(c.amount, c.shares, settings, c.market),
    tax: stocks.calcStockTax(c.amount, c.type, settings, c.market, c.dayTrade, c.date),
    tradeFee: attempt(() => stocks.calcStockFeeForTrade(...c.raw, settings, c.market)),
    tradeTax: attempt(() => stocks.calcStockTaxForTrade(...c.raw, c.type, settings, c.market, c.dayTrade, c.date)),
  };
}));

const flags = [true, false, 1, 0, 2, -1, '1', '0', 'true', 'TRUE', ' Yes ', 'y', 'n', 'false', '是', ' 是\u3000', '否', '', 'on', null, [], {}, '\ufefftrue', '\u0085true'];
const notes = ['[DRIP] 股利再投資', '[DRIP] 股利再投資 | 每股 $90', '[DRIP]股利再投資', '[SYNTH] 股票股利', '[SYNTH] 股票股利配發 | 備註', '股票股利配發', '股票股利', '[SYNTH] 現金股利',
  '一般買進：股票股利配發已確認', '', '備註', '[drip] 股利再投資', '[synth] 股票股利'];
save('stock-marks', series(3000, () => {
  const [flag, note] = [pick(flags), pick(['', '', ' ', '\n\t', '\u3000', '\ufeff', '\u0085', '\u200b', 'x']) + pick(notes)];
  const [type, market, date] = [pick(types), pick(markets), pick(dates)];
  return {
    flag, note, type, market, date, on: stocks.normalizeDayTradeFlag(flag), drip: stocks.isDripSyntheticTransaction(note),
    dividend: stocks.isStockDividendSyntheticTransaction(note), protected: stocks.isProtectedSyntheticTransaction(note),
    markable: stocks.canMarkDayTrade(type, market, date),
  };
}));

save('stock-drip', series(4000, () => {
  const price = pick([90, 100, 0.1, 33.33, 1e-7, 0, -1, rnd() * 100]);
  const shares = pick([10, 1.5, 3, 0.3, 0, -2, 1e6, int(1, 50), rnd() * 20]);
  const c = { reinvest: pick([true, true, true, 1, '是', ...flags]), cashDividend: pick([1000, 0, -1, 0.3, 0.03, shares * price, int(1, 5000)]), reinvestShares: shares, reinvestPrice: price, market: pick(markets) };
  return { ...c, ...attempt(() => stocks.validateDripInput(c)) };
}));

const amount = () => pick([0, 1, 1000, 0.1, 0.30000000000000004, 1e-7, 1.5e-7, 123456.789, 1e21, 1.25e21, 100.5, int(1, 1e6), rnd() * 1000]);
save('stock-hash', series(3000, () => {
  const [date, symbol, type, account, market] = [pick(dates), pick(['2330', 'BRK.B', '', '台積電', 'a\u0001b']), pick(['buy', 'sell', '']), pick(['', 'acc', '0123456789abcdef0123456789abcdef']), pick(markets)];
  const [a, b] = [amount(), amount()];
  return { date, symbol, type, account, market, a, b, trade: stocks.makeStockTxHash(date, symbol, type, a, b, account, market), dividend: stocks.makeDividendHash(date, symbol, a, b, market) };
}));
