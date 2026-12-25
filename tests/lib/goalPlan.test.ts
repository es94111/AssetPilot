import assert from 'node:assert/strict';
import test from 'node:test';

import cases from '@/shared/goal-pace/cases.json';
import { goalTrial, isLagging, monthGap, monthlyNeed, monthlyPace, monthsToFinish } from '../../lib/goalPlan.ts';

const TODAY = '2026-12-24';
const goal = { targetAmount: 60000, targetDate: '2027-12-24', startDate: '2026-06-24', contributedAmount: 24000, remainingAmount: 36000, achieved: false, shortfallAmount: 0, behind: false };

test('每月要存多少，無條件進位；到期或達成就不寫', () => {
  assert.equal(monthlyNeed(goal, TODAY), 3003); // 365 天是 11.99 個月
  assert.equal(monthlyNeed({ ...goal, targetDate: '2027-01-05' }, TODAY), 36000); // 不到一個月就是全部
  assert.equal(monthlyNeed({ ...goal, targetDate: TODAY }, TODAY), null);
  assert.equal(monthlyNeed({ ...goal, achieved: true }, TODAY), null);
});

test('剛開始兩週還看不出速度', () => {
  assert.equal(monthlyPace({ ...goal, startDate: '2026-12-20' }, TODAY), null);
  assert.equal(Math.round(monthlyPace(goal, TODAY)!), 3992);
});

test('照現在的速度，和 App 用同一組數字', () => {
  for (const { name, today, targetDate, saved, targetAmount, savedAtStart, startDate, ...want } of cases) {
    const pace = monthlyPace({ ...goal, targetAmount, targetDate, startDate, contributedAmount: saved, savedAtStart }, today);
    const finish = pace === null ? null : goalTrial(targetAmount - saved, pace, 0, today).date;
    assert.deepEqual({ pace: pace === null ? null : Math.round(pace), finish, gap: finish ? monthGap(targetDate, finish) : 0 }, want, name);
  }
});

test('每月多存 3,000 會提早幾個月', () => {
  assert.deepEqual(goalTrial(36000, 3000, 3000, TODAY), { baseMonths: 12, months: 6, date: '2027-06-24', earlier: 6 });
  assert.deepEqual(goalTrial(36000, 3000, -1000, TODAY), { baseMonths: 12, months: 18, date: '2028-06-24', earlier: -6 });
  assert.deepEqual(goalTrial(36000, 0, 3000, TODAY), { baseMonths: null, months: 12, date: '2027-12-24', earlier: null }); // 現在沒有在存
  assert.deepEqual(goalTrial(36000, 3000, -3000, TODAY), { baseMonths: 12, months: null, date: null, earlier: null });
  assert.equal(monthsToFinish(1_000_000_000, 1), null);
  assert.equal(monthsToFinish(0, 0), 0);
});

test('差不到一個月該存的金額不算落後', () => {
  // 18 個月存 60,000，一個月約 3,300。
  assert.equal(isLagging({ ...goal, behind: true, shortfallAmount: 3000 }, TODAY), false);
  assert.equal(isLagging({ ...goal, behind: true, shortfallAmount: 5000 }, TODAY), true);
  assert.equal(monthGap('2027-11-10', '2028-01-02'), 2);
});
