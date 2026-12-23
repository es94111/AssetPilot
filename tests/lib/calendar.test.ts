import assert from 'node:assert/strict';
import test from 'node:test';
import { addCalendarDays, getCalendarRange, isCalendarIsoDate, listCalendarDates, shiftCalendarAnchor } from '../../lib/calendarDates.ts';


test('month and week ranges are stable date-only intervals', () => {
  const month = getCalendarRange('2026-10-06', 'month');
  assert.deepEqual(month, { from: '2026-09-27', to: '2026-11-07' });
  assert.equal(listCalendarDates(month!).length, 42);

  const week = getCalendarRange('2026-10-06', 'week');
  assert.deepEqual(week, { from: '2026-10-04', to: '2026-10-10' });
  assert.deepEqual(listCalendarDates(week!), [
    '2026-10-04', '2026-10-05', '2026-10-06', '2026-10-07', '2026-10-08', '2026-10-09', '2026-10-10',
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

