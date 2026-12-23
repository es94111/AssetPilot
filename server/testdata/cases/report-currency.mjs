// 報表基準幣別：代碼檢查、來源說明、匯率的選擇，以及整份彙總的換算與捨入差額分配。
import { attempt, int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const { reportRateSourceLabel, resolveReportBaseCurrency } = await lib('reportCurrency');
const { convertReportSummaryToBase, toReportDecimal } = await lib('reportCurrencyConversion');
const { buildReportCurrencyContext } = await lib('reportCurrencyRate');
const { DEFAULT_EXCHANGE_RATES } = await lib('exchangeRateDefaults');
const { ISO_4217_CODES } = await lib('iso4217');

const words = ['', '   ', 'twd', ' usd ', 'Jpy\n', '\ufeffeur', 'ZZZ', 'TW', 'TWDX', '123', 'US$', '台幣', 'ıls', 'ｕｓｄ', 'null', '<script>'];
const sources = ['identity', 'manual', 'exchangerate-api', 'default', 'unknown', '', 'Manual'];
const numbers = ['', '0', '-1', '31.5', '31.', '.5', '1e-9', '1E3', '0x1F', ' 1', '1 ', 'abc', 'NaN', 'Infinity', '-Infinity', '1_000', '0.333333333333333333333333', '-0'];
save('report-currency-text', series(2400, (i) => {
  const code = i < ISO_4217_CODES.length ? ISO_4217_CODES[i].toLowerCase()
    : rnd() < 0.5 ? pick(words) : series(int(2, 4), () => pick([...'abcSTUWDXY19 '])).join('');
  const [source, text] = [pick(sources), rnd() < 0.6 ? pick(numbers) : (rnd() * 10 ** int(-9, 12)).toFixed(int(0, 12))];
  return { code, base: resolveReportBaseCurrency(code), source, label: reportRateSourceLabel(source), text, decimal: toReportDecimal(text).toString() };
}));

const now = Date.parse('2026-12-23T04:00:00Z');
const minute = 60_000;
const currencies = ['USD', 'JPY', 'EUR', 'CAD', 'SEK', 'BHD', 'CLF', 'TWD', 'ZZZ', 'usd', ' cad', '??'];
const rates = ['31.5', '32.123456789', '0.21', '0.00000001', '1e-7', '1E3', '0x1F', '0', '-1', '', 'abc', 'NaN', 'Infinity', ' 31', '1.500'];
const ages = [0, 1, minute, 29 * minute, 30 * minute - 1, 30 * minute, 31 * minute, -1, -minute, 86_400_000];
save('report-currency-context', series(6000, () => {
  const rows = series(int(0, 5), () => ({
    currency: pick(currencies), rate_to_twd: pick(rates),
    updated_at: pick([null, 0, now - pick(ages), now - int(0, 60) * minute]), is_manual: pick([null, 0, 0, 1]),
  }));
  const cached = series(int(0, 4), () => [pick(['USD', 'JPY', 'CAD', 'SEK', 'KWD', 'ZZZ']), { rate: pick(rates), fetchedAt: now - pick(ages) }]);
  const base = pick(currencies);
  const shared = new Map(cached.map(([code, entry]) => [code, { ...entry, source: 'exchangerate-api' }]));
  return { rows, cached: Object.fromEntries(cached), base, now, out: buildReportCurrencyContext(rows, base, DEFAULT_EXCHANGE_RATES, now, shared) };
}));

// 名稱含整數（JavaScript 會排到最前面），金額含相同、為 0、負數、小數與合計不等於總計的情況。
// Node 會逐個最小單位分配差額，所以各組要由同一批金額拆出來，差額太大會跑不完。
const names = ['午餐', '晚餐', '交通', '2026', '7', '007', '4294967294', '4294967295', '-1', '1.5', 'a', '未分類', '10'];
const amount = () => pick([0, 1, 1, 1, 0.1, 0.005, 100, 999.995, -50, int(1, 1e6), int(1, 1e9) / 100, rnd() * 10 ** int(-3, 9)]);
const two = (n) => String(n).padStart(2, '0');
const shuffled = (list) => list.map((v) => [rnd(), v]).sort((a, b) => a[0] - b[0]).map(([, v]) => v);
const split = (values, labels) => {
  const groups = new Map();
  values.forEach((v, i) => {
    const label = values.length <= labels.length && rnd() < 0.5 ? labels[i] : pick(labels);
    groups.set(label, (groups.get(label) ?? 0) + v);
  });
  return [...groups];
};
save('report-currency-summary', series(4000, (i) => {
  const flat = i % 5 === 0 ? pick([1, 0.5, 10]) : null; // 每一組都相同，差額只能依順序分配
  const values = series(int(0, 12), () => flat ?? amount());
  const cat = split(values, shuffled(names)).map(([name, v]) => [name, v, pick(['#111111', '#ef4444'])]);
  const daily = split(values, series(12, (n) => `2026-${two(n + 1)}-${two(int(1, 28))}`));
  const monthly = split(values, series(4, (n) => `2026-${two(12 - n)}`));
  const nodes = split(values, series(12, String)).map(([, v]) => v);
  const rate = pick(['31.5', '0.21', '34.2', '3', '7', '0.00000001', '100.12345678', '1', '0', '-2', 'abc', String(0.5 + rnd() * 40)]);
  const sum = values.reduce((all, v) => all + v, 0);
  const total = rate !== '0.00000001' && rnd() < 0.3 ? sum + int(-2000, 2000) / 100 : sum;
  const base = pick(['USD', 'USD', 'JPY', 'EUR', 'BHD', 'CLF', 'TWD', 'KRW']);
  const summary = {
    catMap: Object.fromEntries(cat.map(([name, v, color]) => [name, { total: v, color }])), categoryBreakdown: nodes.map((v) => ({ total: v })),
    dailyMap: Object.fromEntries(daily), monthlyMap: Object.fromEntries(monthly), total,
  };
  const { out, error } = attempt(() => convertReportSummaryToBase(summary, rate, base));
  return {
    cat, daily, monthly, nodes, total, rate, base, error,
    out: out && {
      cat: Object.entries(out.catMap).map(([name, v]) => [name, v.total, v.color]), daily: Object.entries(out.dailyMap),
      monthly: Object.entries(out.monthlyMap), nodes: out.categoryBreakdown.map((node) => node.total), total: out.total,
    },
  };
}));
