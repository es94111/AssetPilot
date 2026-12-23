// 帳戶：類別與圖示、結帳日與帳單週期、交易對餘額的影響、還款計畫與儲蓄目標。
import { attempt, cross, int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const accounts = await lib('accountHelpers');
const { toAccountCategory } = await lib('accountWriteCore');
const goals = await lib('savingsGoal');

const two = (n) => String(n).padStart(2, '0');
const letters = (n) => series(n, () => pick([...'abcXYZ019-_ 帳戶🌕'])).join('');

const icons = ['', ' ', 'fa-wallet', ' FA-Bank ', 'fa-', 'fa_wallet', 'fas fa-car', 'fa-a_b', 'fa-İ', 'fa-K', 'fa-卡', 'fa-' + 'a'.repeat(40), 'fa-' + 'a'.repeat(41), '\ufefffa-car\u3000'];
const types = ['', '銀行', '信用卡', '現金', '虛擬錢包', '虛擬', '證券帳戶', ' 銀行', 'bank', '其他'];
const categories = ['bank', 'credit_card', 'cash', 'virtual_wallet', 'securities', 'Bank', '', 'other', null, 0, true, 1.5, [], ['bank'], {}];
save('account-kind', series(3000, () => {
  const [icon, type, category] = [rnd() < 0.6 ? pick(icons) : 'fa-' + letters(int(0, 45)), pick(types), pick(categories)];
  return {
    icon, type, category, iconOut: accounts.normalizeAccountIcon(icon), fromType: accounts.categoryFromAccountType(type),
    toType: accounts.accountTypeFromCategory(String(category)), categoryOut: toAccountCategory(category, type),
  };
}));

const days = [null, '', ' ', 0, -1, 1, 31, 32, 0.5, 1.9, 31.9, '15', ' 28 ', '1e1', '0x1f', '0b11', 'abc', '31天', true, false, 1e21];
save('closing-day', series(2000, (i) => {
  const value = i < days.length ? days[i] : pick([pick(days), int(-5, 40), int(-50, 400) / 10, String(int(0, 35)), String(int(0, 350) / 10)]);
  return { value, out: accounts.normalizeStatementClosingDay(value) };
}));

// 每個結帳日都搭配月底、閏年與跨年。日期都是真的日期，呼叫端傳入的今天不會是別的。
const edges = ['2026-01-01', '2026-01-31', '2026-02-28', '2026-03-01', '2026-04-30', '2026-12-31', '2024-02-28', '2024-02-29', '2024-03-01', '2100-02-28', '2100-03-01', '2000-02-29'];
const date = (from = 1990, to = 2110) => new Date(Date.UTC(int(from, to), int(0, 11), int(1, 31))).toISOString().slice(0, 10);
const closing = [null, 0, 32, ...series(31, (i) => i + 1)];
save('statement-cycle', [...cross(closing, edges), ...series(3000, () => [pick(closing), date()])].map(([day, today]) => {
  const count = pick([-1, 0, 1, 2, 12, 36, 37, int(1, 36)]);
  return {
    day, today, count, cycle: accounts.creditCardStatementCycle(day, today),
    cycles: accounts.creditCardStatementCycles(day, today, count), payment: accounts.creditCardPaymentWindow(day, today),
  };
}));

const money = () => pick([0, -5, 0.01, 0.1, 1.005, 33.335, 99.995, int(1, 1e6), int(1, 1e8) / 100, rnd() * 10 ** int(-2, 9)]);
save('account-delta', series(4000, () => {
  const [type, amount, currency, original] = [pick(['income', 'expense', 'transfer_in', 'transfer_out', 'other', '']), money(), pick(['TWD', 'USD', 'jpy', ' usd ', '']), money()];
  const [account, rate] = [pick(['TWD', 'USD', 'JPY']), pick([0, -1, 0.21, 31.5, 32.123456789, rnd() * 100])];
  return { type, amount, currency, original, account, rate, out: accounts.getAccountTransactionDelta({ type, amount, currency, original_amount: original }, account, rate) };
}));

// 每期只存金額，欄位名稱由還款計畫 API 的測試核對。
const rates = [0, 0.0001, 0.01, 0.5, 1, 1.845, 2.3456, 3, 6, 12, 15, 18.25, 36, 99.9999, 100];
const plans = [
  ...cross([1, 2, 100, 12345, 1e6, 1e9], [0, 0.0001, 2.3456, 15, 100], [1, 2, 12, 360, 599, 600]),
  ...series(2400, () => [
    pick([int(1, 1000), int(1, 1e6), int(1, 1e9), int(1, 1e8) / 100]), pick([pick(rates), int(0, 1e6) / 1e4, rnd() * 20]),
    pick([int(1, 12), int(1, 60), int(1, 60), int(1, 60), int(60, 600)]),
  ]),
  [0, 1, 12], [-1, 1, 12], [1000, -1, 12], [1000, 1, 0], [1000, 1, 601],
];
save('amortization', plans.map(([principal, annualRatePercent, periods], i) => {
  const startDate = date(2010, 2040);
  const today = i % 5 ? date(2010, 2060) : startDate;
  const result = attempt(() => {
    const { payments, ...schedule } = goals.buildAmortizationSchedule({ principal, annualRatePercent, periods });
    const progress = goals.computeRepaymentProgress({ startDate, today, schedule: { ...schedule, payments } });
    return { schedule, progress, payments: payments.map((p) => [p.period, p.payment, p.principal, p.interest, p.remainingBalance]) };
  });
  return { principal, annualRatePercent, periods, startDate, today, ...result };
}));

const names = ['買車', ' 旅遊 ', '', '   ', '\ufeff', '名'.repeat(60), '名'.repeat(61), '🌕'.repeat(30), '🌕'.repeat(31), 0, 123, true, false, null, [], ['a', null, 1], {}];
const numbers = [1, 1e9, 1e9 + 1, 0, -1, 1.5, '1000', ' 12 ', '1e3', '', 'abc', null, true, 24, 600, 601, '0x10', 100, 100.0001, 2.34565, 0.00005];
const dates = ['2026-12-31', '2026-02-29', '2024-02-29', '2026-13-01', '2026-1-1', '', null, 20261231, '0001-01-01', '0000-02-29', '0000-02-28', ' 2026-12-31', '2026-12-31\n', '9999-12-31'];
const idsOf = ['', null, 'acc-1', 0, 5, false, true, ['x']];
// 一次只弄錯一兩個欄位，每一條檢查才都會執行到。
const body = (valid, odd) => {
  const out = {};
  for (const [key, value] of Object.entries(valid)) {
    if (rnd() < 0.04) continue; // 沒有這個欄位
    out[key] = rnd() < 0.25 ? pick(odd[key]) : value;
  }
  return out;
};
save('plan-request', series(4000, () => {
  const input = body(
    { name: '信貸' + int(1, 99), principal: int(1, 1e7), annualRatePercent: int(0, 2e5) / 1e4, periods: int(1, 120), startDate: date(), accountId: 'acc-1' },
    { name: names, principal: numbers, annualRatePercent: numbers, periods: numbers, startDate: dates, accountId: idsOf },
  );
  return { input, out: goals.parseRepaymentPlanRequest(input) };
}));
save('goal-request', series(4000, () => {
  const input = body(
    { name: '目標' + int(1, 99), targetAmount: int(1, 1e9), targetDate: date(), accountId: pick(['', 'acc-1']), categoryId: pick(['', 'cat-1']) },
    { name: names, targetAmount: numbers, targetDate: dates, accountId: idsOf, categoryId: idsOf },
  );
  return { input, out: goals.parseSavingsGoalRequest(input) };
}));

const labels = ['買車', '旅遊', '房子', 'Car', 'car', 'CAR', 'café', 'cafe', '10', '9', '緊急預備金', '裝潢', 'ㄅ', 'あ', '-a', 'a b', 'ab', '🌕', '', 'Zoo', 'zoo 2', '退休', '教育基金', '教育 基金'];
save('goal-reminders', series(2000, () => {
  const list = series(int(0, 9), (id) => ({
    id: 'g' + id, name: pick(labels),
    progress: {
      behind: rnd() < 0.8, overdue: rnd() < 0.3, shortfallAmount: pick([0, 100, 100, 5000, int(1, 1e6)]),
      progressPercent: int(0, 1000) / 10, daysRemaining: int(-30, 900), targetDate: date(2026, 2030),
    },
  }));
  const limit = pick([3, 3, 0, 1, 20, -1]);
  return { goals: list, limit, out: goals.buildGoalReminders(list, limit) };
}));
