import assert from 'node:assert/strict';
import test from 'node:test';
import { addCalendarDays, endOfMonth, getCalendarRange, isCalendarIsoDate, listCalendarDates, shiftCalendarAnchor, startOfMonth, startOfWeek } from '../../lib/calendarDates.ts';


test('month and week ranges are stable date-only intervals', () => {
  const month = getCalendarRange('2026-10-06', 'month');
  assert.deepEqual(month, { from: '2026-09-28', to: '2026-11-08' });
  assert.equal(listCalendarDates(month!).length, 42);

  const week = getCalendarRange('2026-10-06', 'week');
  assert.deepEqual(week, { from: '2026-10-05', to: '2026-10-11' });
  assert.deepEqual(listCalendarDates(week!), [
    '2026-10-05', '2026-10-06', '2026-10-07', '2026-10-08', '2026-10-09', '2026-10-10', '2026-10-11',
  ]);
});

test('calendar date math handles leap days, month navigation, and invalid dates', () => {
  assert.equal(isCalendarIsoDate('2024-02-29'), true);
  assert.equal(isCalendarIsoDate('2025-02-29'), false);
  assert.equal(getCalendarRange('2026-02-30', 'month'), null);
  assert.equal(addCalendarDays('2024-02-28', 1), '2024-02-29');
  assert.equal(addCalendarDays('2024-02-29', 1), '2024-03-01');
  assert.equal(shiftCalendarAnchor('2026-01-31', 'month', 1), '2026-02-01');
  assert.equal(shiftCalendarAnchor('2026-01-03', 'week', -1), '2025-12-27');
});


test('一週從星期一開始，星期日算在前一週', () => {
  assert.equal(startOfWeek('2026-12-20'), '2026-12-14');
  assert.equal(startOfWeek('2026-12-21'), '2026-12-21');
  assert.equal(startOfWeek('2027-01-01'), '2026-12-28');
  assert.equal(startOfWeek('2026-02-30'), null);
  // 1 日是星期日的月份，前面有六天是上個月的。
  assert.deepEqual(getCalendarRange('2026-11-15', 'month'), { from: '2026-10-26', to: '2026-12-06' });
});

test('月初與月底跨年、閏年都對', () => {
  assert.equal(startOfMonth('2026-01-31', -1), '2025-12-01');
  assert.equal(endOfMonth('2024-01-31', 1), '2024-02-29');
  assert.equal(endOfMonth('2026-12-05'), '2026-12-31');
});
