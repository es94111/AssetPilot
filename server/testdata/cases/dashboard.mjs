// 儀表板的純計算：比較期間、分類增減、固定收支對帳戶的影響，以及未來 30 天的餘額預測。
import { cross, int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const { buildDashboardChangeDrivers, getDashboardComparisonWindow } = await lib('dashboardInsights');
const { buildScheduledCashOutlook, getScheduledAccountImpactTwd } = await lib('dashboardForecast');

const two = (n) => String(n).padStart(2, '0');
const date = (from, to) => `${int(from, to)}-${two(int(1, 12))}-${two(int(1, 28))}`;

// 換月、換年、閏年，以及 JavaScript 會當成 1900 年代的 0 到 99 年。
const months = ['2024-01', '2024-02', '2024-03', '2025-02', '2025-03', '2026-01', '2026-12', '2027-01', '2100-03', '2000-03', '0000-01', '0000-03', '0004-02', '0004-03', '0099-12', '0100-01', '0100-03', '9999-12'];
const todays = ['2024-02-29', '2024-03-01', '2024-03-30', '2024-03-31', '2025-03-29', '2026-01-31', '2026-12-31', '2027-01-01', '2100-03-31'];
save('dashboard-window', [
  ...cross(months, todays),
  ...series(2200, () => { const today = date(2020, 2030); return [rnd() < 0.4 ? today.slice(0, 7) : date(2019, 2030).slice(0, 7), today]; }),
].map(([month, today]) => ({ month, today, out: getDashboardComparisonWindow(month, today) })));

const names = ['餐飲', '交通', '投資', 'Coffee', 'coffee', 'cafe', 'café', 'A', 'a', 'ａ', '臺灣', '台灣', '分類10', '分類2', '分類 2', '分類-2', '', '🙂', '其他', 'Ωmega', 'öl', 'ol', 'z'];
const amounts = [0, '0', '0.10', '0.20', '0.30', 100, '100', '100.5', 250, '9007199254740993', '0.00000001'];
const category = () => { const name = pick(names); return { type: pick(['income', 'expense']), categoryId: pick([null, name && 'id-' + name, 'c1', 'c2']), name, color: pick(['#111', '#222']), amount: pick(amounts) }; };
save('dashboard-drivers', series(2500, () => {
  const [current, previous, limit] = [series(int(0, 9), category), series(int(0, 9), category), pick([3, 3, 3, 50])];
  return { current, previous, limit, out: buildDashboardChangeDrivers(current, previous, limit) };
}));

const currencies = ['TWD', 'USD', 'JPY', ' usd ', '', 'EUR'];
save('dashboard-impact', series(3000, () => {
  const input = {
    amountTwd: pick([0, 100, 333.33, -5, 25000, 0.005, int(1, 1e7) / 100]), fxFeeTwd: pick([0, 15, 7.5, -3, 0.01]),
    recurringCurrency: pick(currencies), storedFxRate: pick([0, 1, 30, 31.234, 0.2153, -2, int(1, 1e6) / 1e4]),
    accountCurrency: pick(currencies), currentAccountRate: pick([1, 1, 33, 31.234, 0.2153, 0, -1, int(1, 1e6) / 1e4]),
  };
  return { input, out: getScheduledAccountImpactTwd(input) };
}));

const notes = ['', '房租', '薪水', 'Rent', 'rent', 'Netflix', '保險-1', '保險 1', '電信費'];
save('dashboard-outlook', series(2500, () => {
  const today = pick(['2024-01-31', '2024-02-29', '2026-12-31', '2026-12-05', '2027-01-30', '2026-02-30', '', date(2024, 2028)]);
  const start = () => pick([today, date(2023, 2028), `${pick(['2024-01', '2024-02', '2026-12', '2027-01'])}-${two(int(1, 31))}`, '', 'bad']);
  const schedules = series(int(0, 6), () => ({
    id: pick(['r1', 'R1', 'r-1', 'r2', 'r10', 'é', '7']), type: pick(['income', 'expense']), amount: pick([0, 100, 100, 333.33, 5000.1, 25000, -3]),
    frequency: pick(['daily', 'weekly', 'monthly', 'monthly', 'yearly', 'never']), startDate: start(), lastGenerated: pick(['', '', start()]), note: pick(notes), included: rnd() < 0.8,
  }));
  const input = { today, windowDays: pick([30, 30, 30, 1, 0, 400]), startingBalance: pick([0, 1000, 99999, -50, 5000.55]), bankAccountCount: int(0, 2), schedules };
  return { input, out: buildScheduledCashOutlook(input) };
}));
