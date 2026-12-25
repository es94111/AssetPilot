import assert from 'node:assert/strict';
import test from 'node:test';

import { comingDates, daysApart, firstDue, nextPeriod, pendingBetween, perMonth, postedInMonth } from '../../lib/recurringSchedule.ts';

test('每月 31 日過了 2 月之後回到月底，和伺服器的測試相同', () => {
  const rule = { frequency: 'monthly', startDate: '2026-01-31' };
  assert.deepEqual(comingDates(firstDue(rule), rule, 5), ['2026-01-31', '2026-02-28', '2026-03-31', '2026-04-30', '2026-05-31']);
  assert.equal(nextPeriod('2028-01-31', 'monthly', '2026-01-31'), '2028-02-29'); // 閏年
  assert.equal(nextPeriod('2026-12-31', 'monthly', '2026-01-31'), '2027-01-31');
});

test('每年 2 月 29 日，平年是 28 日', () => {
  const rule = { frequency: 'yearly', startDate: '2024-02-29' };
  assert.deepEqual(comingDates('2027-02-28', rule, 3), ['2027-02-28', '2028-02-29', '2029-02-28']);
});

test('每週照開始那天的星期幾，每天就是隔天', () => {
  assert.equal(nextPeriod('2026-12-24', 'weekly', '2026-12-03'), '2026-12-31'); // 都是星期四
  assert.equal(nextPeriod('2026-12-24', 'weekly', '2026-12-07'), '2026-12-28'); // 改成星期一，從下一週開始
  assert.equal(nextPeriod('2026-12-20', 'weekly', '2026-12-06'), '2026-12-27'); // 星期日算那一週的最後一天
  assert.equal(nextPeriod('2026-12-31', 'daily', '2026-01-01'), '2027-01-01');
});

test('改過開始日期不會早於新的日期，看不懂的週期沒有下一次', () => {
  assert.equal(nextPeriod('2026-12-05', 'monthly', '2027-03-10'), '2027-03-10');
  assert.equal(nextPeriod('2026-12-05', 'hourly', '2026-12-05'), '');
  assert.equal(firstDue({ frequency: 'hourly', startDate: '2026-12-05' }), '');
  assert.equal(firstDue({ frequency: 'monthly', startDate: '' }), '');
  assert.equal(firstDue({ frequency: 'monthly', startDate: '2026-10-05', lastGenerated: '2026-12-05' }), '2027-01-05');
});

test('這個月已經入帳幾次、還有哪幾次', () => {
  const rent = { frequency: 'monthly', startDate: '2025-10-05', lastGenerated: '2026-12-05' };
  assert.equal(postedInMonth(rent, '2026-12'), 1);
  assert.equal(postedInMonth(rent, '2027-01'), 0);
  assert.deepEqual(pendingBetween(rent, '2026-12-01', '2026-12-31'), []);
  assert.deepEqual(pendingBetween(rent, '2027-01-01', '2027-02-28'), ['2027-01-05', '2027-02-05']);
  // 2026/10/1 是星期四，那一週的星期五也要算進 10 月。
  const weekly = { frequency: 'weekly', startDate: '2026-01-02', lastGenerated: '2026-10-16' };
  assert.equal(postedInMonth(weekly, '2026-10'), 3);
  assert.deepEqual(pendingBetween(weekly, '2026-10-01', '2026-10-31'), ['2026-10-23', '2026-10-30']);
  assert.equal(postedInMonth({ frequency: 'yearly', startDate: '2024-05-20', lastGenerated: '2026-05-20' }, '2026-05'), 1);
  assert.equal(postedInMonth({ frequency: 'daily', startDate: '2026-12-10', lastGenerated: '2026-12-24' }, '2026-12'), 15);
  assert.equal(postedInMonth({ frequency: 'daily', startDate: '2026-12-10', lastGenerated: null }, '2026-12'), 0);
});

test('平均每月與相差天數', () => {
  assert.equal(perMonth(1200, 'yearly'), 100);
  assert.equal(perMonth(500, 'monthly'), 500);
  assert.equal(Math.round(perMonth(100, 'weekly')), 435);
  assert.equal(Math.round(perMonth(100, 'daily')), 3042);
  assert.equal(daysApart('2026-12-24', '2027-01-05'), 12);
});
