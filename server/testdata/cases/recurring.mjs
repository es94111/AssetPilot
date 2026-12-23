// 固定收支入帳時，把台幣金額換回原幣。
import assert from 'node:assert/strict';
import Decimal from 'decimal.js';
import { file, int, lib, pick, save, series } from '../cases-kit.mjs';

// 這段計算寫在 processOneRecurring 裡面，沒有另外匯出。原始碼改了就要跟著更新這裡。
const source = file('lib/recurringHelpers.ts').replace(/\s+/g, ' ');
for (const line of [
  "if (rCurrency === 'TWD') { rOriginalAmount = r.amount as number; }",
  'const fxRateDecimal = new Decimal(rFxRate); const twdAmountDecimal = new Decimal(r.amount as number);',
  'twdAmountDecimal.dividedBy(fxRateDecimal).toDecimalPlaces(2, Decimal.ROUND_HALF_UP).toNumber()',
]) assert(source.includes(line), line);

const rates = ['32.5', '0.21', '3', '7', '0.00000001', '1e-7', '99999999.99999999', '31.123456789', '0.0052', '1', '6', '0x10', ' 32', '', 'abc', '0', '-1', '1,000', '32.'];
save('recurring-original', series(3000, (i) => {
  const twd = pick([int(1, 100), int(1, 99999), int(1, 1e9), int(1, 9999999) / 100, 1e15, 0]);
  const rate = i < rates.length ? rates[i] : pick([pick(rates), String(int(1, 9999999) / 100000), String(int(1, 5000) / 100)]);
  const currency = pick(['TWD', 'USD', 'JPY', 'USD', 'EUR']);
  let out = null;
  try {
    out = currency === 'TWD' ? twd : new Decimal(twd).dividedBy(new Decimal(rate)).toDecimalPlaces(2, Decimal.ROUND_HALF_UP).toNumber();
  } catch { /* 看不懂的匯率不能入帳 */ }
  // 資料表的檢查條件會拒絕負數與無限大，Node 也是整筆略過。
  if (!(Number.isFinite(out) && out >= 0)) out = null;
  return { twd, currency, rate, out };
}));

// 修改起始日或週期之後的進度。月底、閏年與看不懂的日期都要有。
const { rescheduleLastGenerated } = await lib('recurringSchedule');
const day = (ms) => new Date(ms).toISOString().slice(0, 10);
const edges = ['2024-02-29', '2025-02-28', '2026-01-31', '2026-02-28', '2026-12-31', '2027-01-01', '2026-12-20', '2026-12-21', '2026-02-31', '2026-1-5', 'bad'];
save('recurring-reschedule', series(4000, (i) => {
  const start = i % 5 === 0 ? pick(edges) : day(Date.UTC(2020, 0, int(1, 3000)));
  const near = Date.parse(start) + int(-500, 900) * 864e5;
  const last = i % 7 === 0 || Number.isNaN(near) ? pick([...edges, '', null]) : day(near);
  const frequency = pick(['daily', 'weekly', 'monthly', 'yearly', 'hourly']);
  return { last, frequency, start, out: rescheduleLastGenerated(last, frequency, start) };
}));
