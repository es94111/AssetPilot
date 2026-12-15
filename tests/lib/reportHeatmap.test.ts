import assert from 'node:assert/strict';
import test from 'node:test';
import {
  addDays,
  buildHeatmap,
  calendarYearRange,
  createHeatmapLeveler,
  heatmapYears,
  rollingYearRange,
  weekdayOf,
} from '../../lib/reportHeatmap.ts';

test('rollingYearRange ends today and starts on the Sunday 52 weeks back', () => {
  const range = rollingYearRange('2026-12-15');
  assert.equal(range.to, '2026-12-15');
  assert.equal(weekdayOf(range.from), 0);
  assert.equal(range.from, '2025-12-14');
});

test('calendarYearRange covers the whole year, leap years included', () => {
  assert.deepEqual(calendarYearRange(2024), { from: '2024-01-01', to: '2024-12-31' });
  assert.equal(addDays('2024-02-28', 1), '2024-02-29');
});

test('createHeatmapLeveler is monotonic, keeps the maximum darkest and ignores empty days', () => {
  const levelOf = createHeatmapLeveler([100, 200, 300, 400, 0, -5]);
  assert.equal(levelOf(0), 0);
  assert.equal(levelOf(-1), 0);
  assert.equal(levelOf(100), 1);
  assert.equal(levelOf(200), 2);
  assert.equal(levelOf(300), 3);
  assert.equal(levelOf(400), 4);
  const outlier = createHeatmapLeveler([50, 60, 70, 30_000]);
  assert.equal(outlier(30_000), 4);
  assert.equal(outlier(50), 1, 'one huge day must not wash out the others');
});

test('createHeatmapLeveler gives equal amounts the same level', () => {
  const levelOf = createHeatmapLeveler([500, 500, 500]);
  assert.equal(levelOf(500), 4);
  assert.equal(createHeatmapLeveler([])(500), 0);
  const recurring = createHeatmapLeveler([50, 50, 50, 50, 50, 50, 50, 3000]);
  assert.ok(recurring(50) < 4, 'a repeated everyday amount must not look like the biggest day');
  assert.equal(recurring(3000), 4);
});

test('buildHeatmap lays days out in Sunday-first weeks and pads outside the range', () => {
  const model = buildHeatmap({ '2026-12-01': 120.5, '2026-12-15': 79.5, '2026-11-30': 999 }, '2026-12-01', '2026-12-15');
  assert.equal(model.weeks.length, 3);
  for (const week of model.weeks) {
    assert.deepEqual(week.map((cell) => cell.weekday), [0, 1, 2, 3, 4, 5, 6]);
  }
  // 2026-12-01 is a Tuesday, so Sunday/Monday of that week are padding.
  assert.equal(model.weeks[0][0].date, '2026-11-29');
  assert.equal(model.weeks[0][0].inRange, false);
  assert.equal(model.weeks[0][1].amount, 0, 'amounts outside the range are ignored');
  assert.equal(model.weeks[0][2].amount, 120.5);
  assert.equal(model.weeks[2][2].date, '2026-12-15');
  assert.equal(model.weeks[2][3].inRange, false);
  assert.equal(model.total, 200);
  assert.equal(model.activeDays, 2);
  assert.equal(model.maxAmount, 120.5);
  assert.equal(model.maxDate, '2026-12-01');
  assert.deepEqual(model.levelRanges.map((range) => range.level), [1, 4]);
});

test('buildHeatmap places month labels once per month without crowding', () => {
  const range = rollingYearRange('2026-12-15');
  const model = buildHeatmap({}, range.from, range.to);
  assert.equal(model.weeks.length, 53);
  assert.equal(model.total, 0);
  assert.equal(model.maxDate, null);
  const keys = model.monthLabels.map((label) => `${label.year}-${label.month}`);
  assert.equal(new Set(keys).size, keys.length);
  assert.equal(keys[0], '2025-12');
  assert.equal(keys.at(-1), '2026-12');
  for (let index = 1; index < model.monthLabels.length; index += 1) {
    assert.ok(model.monthLabels[index].weekIndex - model.monthLabels[index - 1].weekIndex >= 3);
  }
});

test('buildHeatmap sums with decimal precision and rejects invalid ranges', () => {
  const model = buildHeatmap({ '2026-01-01': 0.1, '2026-01-02': 0.2 }, '2026-01-01', '2026-01-31');
  assert.equal(model.total, 0.3);
  assert.throws(() => buildHeatmap({}, '2026-02-01', '2026-01-01'), RangeError);
  assert.throws(() => buildHeatmap({}, '2026-02-30', '2026-03-01'), RangeError);
});

test('zero-valued records remain distinct from empty days after currency conversion', () => {
  const model = buildHeatmap({ '2024-02-29': 0 }, '2024-02-28', '2024-02-29');
  assert.equal(model.activeDays, 1);
  assert.equal(model.total, 0);
  assert.equal(model.maxDate, '2024-02-29');
  assert.equal(model.weeks[0][3].level, 0);
  assert.equal(model.weeks[0][4].level, 1);
});

test('invalid dates and missing amounts do not skew counts or color ranks', () => {
  const model = buildHeatmap({
    '2025-02-29': 999, '2025-02-28': 10, '2025-02-27': null, '2025-02-26': '',
  }, '2025-02-01', '2025-03-01');
  assert.equal(model.activeDays, 1);
  assert.equal(model.maxDate, '2025-02-28');
  assert.deepEqual(model.levelRanges, [{ level: 4, min: 10, max: 10 }]);
});

test('the year menu replaces the oldest year at midnight on January 1', () => {
  assert.deepEqual(heatmapYears('2026-12-31'), [2026, 2025, 2024, 2023, 2022]);
  assert.deepEqual(heatmapYears('2027-01-01'), [2027, 2026, 2025, 2024, 2023]);
});
