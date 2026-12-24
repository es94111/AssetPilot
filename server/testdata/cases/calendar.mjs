// 行事曆：使用者時區的今天、檢視範圍、三種事件的欄位與排序、固定收支展開，以及每日合計。
import { cross, int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const { buildCalendarDailyTotals, buildCalendarEvents, getTodayInTimezone } = await lib('calendarEvents');
const { getCalendarRange } = await lib('calendarDates');

const two = (n) => String(n).padStart(2, '0');
const anchors = ['2024-02-29', '2025-02-28', '2026-01-31', '2026-12-31', '2027-01-01', '2100-02-28', '2000-02-29', '1999-12-31', '9999-11-30', '9999-12-31', '0000-01-01', '0099-12-31', '0100-01-31', '2026-02-30', '2026-2-1', ''];
const zones = ['Asia/Taipei', 'America/Los_Angeles', 'Pacific/Kiritimati', 'Pacific/Pago_Pago', 'Asia/Kathmandu', 'UTC', 'not/a-timezone', ''];
const instants = ['2024-02-29T07:59:59.999Z', '2024-02-29T08:00:00Z', '2026-12-31T15:59:59Z', '2026-12-31T16:00:00Z', '2026-03-08T10:00:00Z', '2026-11-01T08:30:00Z'];
save('calendar-range', [
  ...cross(anchors, ['month', 'week'], zones, instants),
  ...series(1500, () => [`${int(1990, 2040)}-${two(int(1, 12))}-${two(int(1, 31))}`, pick(['month', 'week']), pick(zones), new Date(int(1.5e12, 2e12)).toISOString()]),
].map(([anchor, view, zone, at]) => ({ anchor, view, zone, at, range: getCalendarRange(anchor, view), today: getTodayInTimezone(zone, Date.parse(at)) })));

// 舊資料的 ID 不一定是 UUID，混入大小寫、符號、長短不同與中文。
const ids = ['a', 'A', 'b', 'B', 'a-1', 'a1', 'a10', 'a2', 'a_1', 'tx-1', 'tx-10', 'tx1', 'fixture:1', 'z', 'Z9', 'é', 'e', '帳', '7', '-7'];
const uuid = () => series(5, (i) => series([8, 4, 4, 4, 12][i], () => pick([...'0123456789abcdef'])).join('')).join('-');
const id = () => rnd() < 0.5 ? pick(ids) : uuid();
const maybe = (value) => rnd() < 0.2 ? null : value;
const day = (range) => rnd() < 0.7
  ? `${range.from.slice(0, 7)}-${two(int(1, 31))}`
  : pick([range.from, range.to, '2026-02-30', '2026-2-3', '', `${range.to.slice(0, 7)}-0${int(1, 9)}`]);
const money = () => pick([0, 1, 100, 12.34, int(1, 1e6) / 100]);
save('calendar-events', series(3000, () => {
  const range = getCalendarRange(pick(['2024-02-29', '2025-02-01', '2026-01-31', '2026-02-10', '2026-12-31', '2028-02-29', '0100-01-05', '0099-06-01']), pick(['month', 'month', 'week']));
  const transactions = series(int(0, 6), () => ({
    id: id(), date: day(range), type: pick(['income', 'expense', 'transfer_in', 'transfer_out']), amount: money(),
    currency: pick([null, '', 'TWD', 'USD']), note: maybe('備註'), category_name: maybe('餐飲'), account_name: maybe('現金'),
  }));
  const dividends = series(int(0, 3), () => ({
    id: id(), date: day(range), cash_dividend: maybe(money()), stock_dividend_shares: maybe(money()),
    note: maybe('配息'), symbol: maybe('2330'), stock_name: maybe('台積電'), currency: pick([null, 'TWD', 'USD']),
  }));
  const year = Number(range.from.slice(0, 4));
  const date = () => `${String(year - int(0, 3)).padStart(4, '0')}-${pick(['01-31', '02-28', '02-29', '03-31', '12-31', '10-05'])}`;
  const recurringSchedules = series(int(0, 4), () => ({
    id: id(), type: pick(['income', 'expense']), frequency: pick(['daily', 'weekly', 'monthly', 'monthly', 'yearly', 'never']),
    start_date: pick([date(), date(), range.from, range.to, null, '', 'bad']), last_generated: pick([null, '', date(), range.from]), is_active: 1,
    amount: money(), fx_rate: pick([null, '', '1', '31.5', '0', 'abc', '0.21', '-2']), note: maybe('房租'),
    currency: pick([null, 'TWD', 'USD', 'JPY']), category_name: maybe('居住'), account_name: maybe('銀行'),
  }));
  const totals = series(int(0, 6), () => ({ date: day(range), type: pick(['income', 'expense', 'transfer_in']), total: money() }));
  return {
    range, transactions, dividends, recurringSchedules, totals,
    events: buildCalendarEvents({ range, transactions, dividends, recurringSchedules }), daily: buildCalendarDailyTotals(range, totals),
  };
}));
