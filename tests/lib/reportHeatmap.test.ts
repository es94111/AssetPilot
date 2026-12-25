import assert from 'node:assert/strict';
import test from 'node:test';
import { addDays, calendarYearRange, heatmapYears, rollingYearRange, weekdayOf } from '../../lib/reportHeatmap.ts';

test('最近一年到今天為止，從 52 週前的星期一開始', () => {
  const range = rollingYearRange('2026-12-15');
  assert.deepEqual(range, { from: '2025-12-15', to: '2026-12-15' });
  assert.equal(weekdayOf(range.from), 1);
  assert.equal(rollingYearRange('2026-12-20').from, '2025-12-15', '星期日算在前一週');
});

test('calendarYearRange covers the whole year, leap years included', () => {
  assert.deepEqual(calendarYearRange(2024), { from: '2024-01-01', to: '2024-12-31' });
  assert.equal(addDays('2024-02-28', 1), '2024-02-29');
  assert.throws(() => addDays('2026-02-30', 1), RangeError);
});

test('the year menu replaces the oldest year at midnight on January 1', () => {
  assert.deepEqual(heatmapYears('2026-12-31'), [2026, 2025, 2024, 2023, 2022]);
  assert.deepEqual(heatmapYears('2027-01-01'), [2027, 2026, 2025, 2024, 2023]);
});
