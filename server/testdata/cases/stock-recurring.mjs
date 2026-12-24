// 定期定額的日期推算、台美股開市日，以及台股假日表的快取。
import { stripTypeScriptTypes } from 'node:module';
import { cross, file, int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const { getNextStockRecurringDate } = await lib('stockRecurringHelpers');

// 開市日的函式沒有匯出。取出原始碼的那一段另外載入，答案仍由現行程式產生。
const source = file('lib/stockRecurringHelpers.ts');
const from = source.indexOf('const twseHolidayCache');
const to = source.indexOf('async function resolveStockPrice');
if (from < 0 || to < from) throw new Error('stockRecurringHelpers.ts 的開市日函式已經搬動，請更新這裡');
const { twseHolidayCache, fetchTwseHolidaySet, usMarketHolidays, nextUsTradingDay, nextTwseTradingDay } = await import(
  'data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(source.slice(from, to)) +
    '\nexport { twseHolidayCache, fetchTwseHolidaySet, usMarketHolidays, nextUsTradingDay, nextTwseTradingDay };').toString('base64'));

const day = (ms) => new Date(ms).toISOString().slice(0, 10);
const days = (first, last) => series((Date.parse(last) - Date.parse(first)) / 864e5 + 1, (i) => day(Date.parse(first) + i * 864e5));

// 每個月底與閏年前後全部列出，其餘抽樣。
const freqs = ['daily', 'weekly', 'monthly', 'yearly'];
const edges = days('1999-01-01', '2004-12-31').concat(days('2095-01-01', '2101-01-05')).filter((d) => /-(01|28|29|30|31)$/.test(d));
const odd = ['', '2026-1-5', '20260105', '2026-02-29', '2026-02-31', '2026-04-31', '2026-13-01', '2026-00-10', '2026-01-00', ' 2026-01-05', '2026-01-05T00:00', '0050-01-31', '0099-12-31', '0100-02-28'];
save('stock-recurring-next', [
  ...cross([...edges, ...odd], freqs), ...cross(['2026-01-31', '2024-02-29'], ['', 'Monthly', 'hourly']),
  ...series(2000, () => [day(Date.UTC(1990, 0, int(1, 40000))), pick(freqs)]),
].map(([date, freq]) => ({ date, freq, out: getNextStockRecurringDate(date, freq) })));

// 1990 到 2100 年的每一天。每筆是一年：休市日，以及每一天順延後的日期（和當天相同的不列）。
// 一年一筆只有 111 筆，所以拆成每個月一筆，再加上看不懂的日期。
const strange = ['2026-02-31', '2026-02-29', '2026-1-3', '2026-01-3', '0050-01-01', '0099-12-31', '2026-13-01'];
const moved = (list, next) => Object.fromEntries(list.map((d) => [d, next(d)]).filter(([d, n]) => d !== n));
save('stock-us-days', [
  ...cross(series(111, (i) => 1990 + i), series(12, (i) => i + 1)).map(([year, month]) => {
    const list = days(day(Date.UTC(year, month - 1, 1)), day(Date.UTC(year, month, 0)));
    return { dates: list, moved: moved(list, nextUsTradingDay), holidays: list.filter((d) => usMarketHolidays(year).has(d)) };
  }),
  ...series(700, () => { const list = [pick(strange), day(Date.UTC(1990, 0, int(1, 40000)))]; return { dates: list, moved: moved(list, nextUsTradingDay), holidays: null }; }),
]);

// 台股另外要避開假日表。長假超過 60 天時會停在第 60 天。
save('stock-tw-days', series(4000, (i) => {
  const start = Date.UTC(2020, 0, int(1, 4000));
  const length = i % 50 === 0 ? int(55, 90) : int(0, 12);
  const holidays = series(length, (n) => day(start + n * 864e5)).filter(() => rnd() < (i % 50 === 0 ? 1 : 0.7));
  const date = i % 40 === 1 ? pick(strange) : day(start + int(0, 4) * 864e5);
  return { date, holidays, out: nextTwseTradingDay(date, new Set(holidays)) };
}));

// 假日表：每一步先讓時間前進，再要一次。reply 是對方這次會回的內容，沒有連線時不會用到。
const items = [
  { Date: '1150101', Name: '中華民國開國紀念日' }, { Date: '1150102', Name: '國曆新年開始交易日' }, { Date: '1150211', Name: '農曆春節前最後交易日' },
  { Date: '1150212', Name: '市場無交易，僅辦理結算交割作業' }, { Date: '1150216' }, { Date: '0991231', Name: '' }, { Date: '115/01/01', Name: '格式不同' },
  { Date: 1150217, Name: '數字' }, { Name: '沒有日期' }, { Date: '1150218', Name: 5 }, { Date: '11501011', Name: 'x' }, { Date: '１１５０１０１', Name: '全形' }, 'text', 7, {},
];
const replies = () => pick([
  ...series(6, () => ({ status: 200, body: JSON.stringify(series(int(0, 5), () => pick(items))) })),
  { status: 200, body: '{}' }, { status: 200, body: 'null' }, { status: 200, body: '[null]' }, { status: 200, body: '<html>' }, { status: 500, body: '[]' }, { status: 0, body: '' },
]);
const RealDate = Date;
let clock = 0;
let calls = 0;
let reply;
globalThis.Date = class extends RealDate { static now() { return clock; } };
const network = globalThis.fetch;
globalThis.fetch = async () => {
  calls++;
  if (reply.status === 0) throw new TypeError('fetch failed');
  return new Response(reply.body, { status: reply.status });
};
const holidays = [];
for (let i = 0; i < 2000; i++) {
  Object.assign(twseHolidayCache, { set: null, timestamp: 0, lastFailedAt: 0 });
  clock = RealDate.UTC(2026, 11, 23);
  const steps = [];
  for (let n = 0; n < 6; n++) {
    const wait = pick([0, 1, 299_999, 300_000, 300_001, 86_399_999, 86_400_000, 86_400_001]);
    clock += wait;
    calls = 0;
    reply = replies();
    const out = [...await fetchTwseHolidaySet()].sort();
    steps.push({ wait, ...reply, fetched: calls === 1, out });
  }
  holidays.push({ steps });
}
globalThis.Date = RealDate;
globalThis.fetch = network;
save('stock-tw-holidays', holidays);

// 起始日決定每一期是哪一天，也可能改過，和上一期差很遠。
const anyDay = () => pick([pick(edges), pick(edges), pick(odd), day(Date.UTC(1990, 0, int(1, 40000)))]);
save('stock-recurring-anchored', series(4000, () => {
  const start = anyDay();
  const near = Date.parse(start) + int(-40, 800) * 864e5;
  const [date, freq] = [Number.isNaN(near) || rnd() < 0.2 ? anyDay() : day(near), pick(freqs)];
  return { date, freq, start, out: getNextStockRecurringDate(date, freq, start) };
}));
