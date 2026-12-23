// 多個群組共用的小函式：幣別代碼、日期輸入、台幣換算、股票市場規則與舊格式的密文。
import { attempt, cross, int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const accounts = await lib('accountHelpers');
const words = ['TWD', 'usd', ' Jpy ', 'EUR', 'cny\n', 'XAU', 'US', 'USDT', 'U5D', '', '   ', '\ufeffusd', 'ｕｓｄ', 'ßa', 'ıls', 'ﬆx', '台幣', 'null', '0', 'NaN', 'u sd'];
const code = () => rnd() < 0.5 ? pick(words) : series(int(1, 4), () => pick([...'abcXYZ19 -'])).join('');
save('currency-code', series(2500, () => {
  const text = code();
  return { text, parsed: accounts.parseCurrencyCode(text), normalized: accounts.normalizeCurrency(text) };
}));

const two = (n) => String(n).padStart(2, '0');
const oddDates = ['', 'abc', '2026-01-01T00:00:00Z', '２０２６-01-01', '20260101 ', '2026/001/1', '2026.01.01'];
save('date-input', series(4000, (i) => {
  const [y, m, d] = [pick([0, 50, 99, 100, 1900, 1999, 2000, 2024, 2025, 2026, 2100, 9999]), int(0, 13), int(0, 32)];
  const year = String(y).padStart(4, '0');
  const text = pick([
    `${year}-${two(m)}-${two(d)}`, `${year}${two(m)}${two(d)}`, `${year}/${m}/${d}`, `${year}/${two(m)}/${two(d)}`,
    ` ${year}-${two(m)}-${two(d)}\n`, `${year}-${m}-${d}`, `${d}/${m}/${year}`, `${year}/${m}-${d}`, oddDates[i % oddDates.length],
  ]);
  return { text, out: accounts.normalizeDate(text) };
}));

// 只測有指定匯率或台幣的情況，不需要資料庫。查詢資料庫的部分由 internal/rates 的測試核對。
// 換算後超過 JavaScript 數字上限時 Node 得到 Infinity，Go 回傳錯誤，所以不列入。
const amounts = [0, -1, 0.001, 0.004, 0.005, 0.01, 0.1, 0.29, 1, 1.005, 12.34, 33.335, 99.995, 1234.5678, 1e6, 123456789.12, 9007199254740991, 1e21, 5e-324, 1e200];
const fx = ['', ' ', '0', '-1', '+31.5', '31.5', '31.', '.5', '0.21', '1e1', '1E-3', '1e-9', '0.000000005', '0.123456785', '32.123456789', '1_000.5', '1__0', '_1', '1_',
  '0x1F', '0b101', '0o17', 'Infinity', '-Infinity', 'NaN', 'abc', '-abc', '--1', ' 31.5', '31.5 ', '31,5', '1e', '.', '99999999999999999999.99999999', '0.333333333333333333333333'];
save('convert-twd', [
  ...cross(amounts, fx, ['USD', 'twd']).map(([amount, rate, currency]) => ({ amount, rate, currency })).filter((c) => c.rate.trim() || c.currency === 'twd'),
  ...series(3000, () => ({
    amount: pick([int(1, 1e6), int(1, 1e8) / 100, rnd() * 10 ** int(-3, 9)]), currency: pick(['USD', 'JPY', 'EUR', 'TWD']),
    rate: pick([(rnd() * 100).toFixed(int(0, 12)), String(rnd() * 40), String(int(1, 400) / 10)]),
  })),
].map((c) => ({ ...c, ...attempt(() => accounts.convertToTwd(c.amount, c.currency, c.rate, 'nobody')) })));

const market = await lib('stockMarket');
const symbols = ['2330', '0050', '00878b', 'aapl', 'BRK.B', 'brk b', ' TSLA ', 'A', '1A', 'TOOLONGSYMBOL', 'TWELVECHARSX', '', '台積電', 'a-b.c', 'ß', '123456789', '\u3000msft\u3000'];
save('stock-market', series(4000, () => {
  const [value, symbol] = [pick(['TW', 'US', 'us', ' Us\n', 'tw', '', 'JP', 'ＵＳ', 'usa']), pick(symbols)];
  const shares = pick([0, -1, 0.5, 1, 1.5, 1000, 1e21, 0.1 + 0.2, int(1, 5000), rnd() * 100]);
  const [amount, price] = [pick([0, 100, 1e5, rnd() * 1e6]), pick([0, -5, 0.01, 12.5, 587, rnd() * 1000])];
  return {
    market: value, symbol, shares, amount, price,
    normalized: market.normalizeStockMarket(value), currency: market.stockCurrency(value), valid: market.isValidStockShareQuantity(shares, value),
    affordable: market.calculateStockSharesForAmount(amount, price, value), clean: market.normalizeStockSymbol(symbol, value),
    validSymbol: market.isValidStockSymbol(symbol, value), yahoo: market.yahooSymbol(symbol), key: market.stockMarketKey(value, symbol),
  };
}));

const { encryptSecret } = await lib('apiTokenCore');
save('plain-secret', series(2000, (i) => {
  const master = pick(['master', '主密鑰', '0'.repeat(64), 'k'.repeat(200)]) + (i % 7);
  const plain = series(int(0, 40), () => pick([...'abcXYZ019 {}":/台幣🌕'])).join('');
  return { master, plain, $payload: encryptSecret(plain, master) };
}));
