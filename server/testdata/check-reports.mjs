import assert from 'node:assert/strict';

// The generator sees inputs only. Check the worked examples again before
// recording a new digest, independently of the live TypeScript functions.
function goal(scenario, contributedAmount, expected, overrides = {}) {
  const input = {
    startDate: '2026-12-30', today: '2027-01-01', targetDate: '2027-01-03',
    targetAmount: 100, contributedAmount, ...overrides,
  };
  return { fields: { scenario, input }, expected };
}

const goals = [
  goal('on-pace', 50, { behind: false, expectedAmount: 50, requiredDailyAmount: 25,
    progressPercent: 50, projectedCompletionDate: '2027-01-03' }),
  goal('half-cent', 49.995, { behind: true, contributedAmount: 50, shortfallAmount: 0.01,
    remainingAmount: 50.01, projectedCompletionDate: '2027-01-04' }),
  goal('rounded-shortfall', 49.999, { behind: true, shortfallAmount: 0, expectedAmount: 50 }),
  goal('rounded-progress', 99.999, { achieved: false, progressPercent: 100, remainingAmount: 0,
    projectedCompletionDate: '2027-01-02' }),
  goal('half-tenth-percent', 1.25, { progressPercent: 1.3, requiredDailyAmount: 49.38 }),
  goal('negative-balance', -100, { contributedAmount: 0, remainingAmount: 100, projectedCompletionDate: null }),
  goal('blank-balance', '', { contributedAmount: 0, behind: true, projectedCompletionDate: null }),
  goal('before-start', 0.000001, { expectedAmount: 0, behind: false, daysRemaining: 5,
    projectedCompletionDate: null }, { today: '2026-12-29' }),
  goal('due-today', 0, { overdue: false, behind: true, daysRemaining: 0, requiredDailyAmount: 0 },
    { today: '2027-01-03' }),
  goal('overdue', 80, { overdue: true, shortfallAmount: 20, daysRemaining: 0, projectedCompletionDate: '2027-01-05' },
    { today: '2027-01-04' }),
  goal('late-success', 101, { achieved: true, overdue: false, progressPercent: 100, remainingAmount: 0,
    projectedCompletionDate: '2027-01-04' }, { today: '2027-01-04' }),
  goal('single-day', 0, { expectedAmount: 0, daysRemaining: 0, overdue: false, behind: false },
    { startDate: '2027-01-01', targetDate: '2027-01-01' }),
  goal('leap-month', 50, { expectedAmount: 50, daysRemaining: 1, projectedCompletionDate: '2024-03-01' },
    { startDate: '2024-02-28', today: '2024-02-29', targetDate: '2024-03-01' }),
  goal('upper-limit', 500000000, { expectedAmount: 500000000, requiredDailyAmount: 250000000, behind: false },
    { targetAmount: 1000000000 }),
  goal('last-projectable-day', 1, { projectedCompletionDate: '9999-12-31' },
    { startDate: '9999-12-28', today: '9999-12-29', targetDate: '9999-12-31', targetAmount: 3 }),
  goal('five-digit-year', 1, { projectedCompletionDate: null },
    { startDate: '9999-12-28', today: '9999-12-29', targetDate: '9999-12-31', targetAmount: 4 }),
  goal('overflow-with-one-unit', 1, { projectedCompletionDate: null, shortfallAmount: 499999999,
    requiredDailyAmount: 499999999.5 }, { targetAmount: 1000000000 }),
];

function heat(scenario, from, to, daily, expected, levels = {}) {
  return { fields: { scenario, daily, from, to }, expected, levels };
}

const heatmaps = [
  heat('empty', '2026-12-31', '2027-01-01', {}, { activeDays: 0, total: 0, maxDate: null, levelRanges: [] }),
  heat('zero-vs-absent', '2026-01-01', '2026-01-03', { '2026-01-02': '0' },
    { activeDays: 1, total: 0, maxDate: '2026-01-02' }, { '2026-01-01': 0, '2026-01-02': 1, '2026-01-03': 0 }),
  heat('decimal-year-end', '2026-12-31', '2027-01-01', { '2026-12-31': 0.1, '2027-01-01': '0.2' },
    { total: 0.3, activeDays: 2, maxDate: '2027-01-01' }),
  heat('tie-at-maximum', '2024-02-28', '2024-03-03', { '2024-03-03': 9, '2024-02-29': 9 },
    { total: 18, maxDate: '2024-02-29' }, { '2024-02-29': 4, '2024-03-03': 4 }),
  heat('equal-ranks', '2027-01-03', '2027-01-09', {
    '2027-01-03': 1, '2027-01-04': 2, '2027-01-05': 2, '2027-01-06': 2, '2027-01-07': 2,
    '2027-01-08': 10, '2027-01-09': 1000000000,
  }, { total: 1000000019, activeDays: 7, maxDate: '2027-01-09' },
    { '2027-01-03': 1, '2027-01-04': 2, '2027-01-07': 2, '2027-01-08': 4, '2027-01-09': 4 }),
  heat('ignore-invalid', '2025-02-25', '2025-03-04', {
    '2025-02-24': 99, '2025-02-25': -1, '2025-02-26': '', '2025-02-27': ' ', '2025-02-28': null,
    '2025-02-29': 99, '2025-03-01': 'bad', '2025-03-02': false, '2025-03-03': '0.000001', '2025-03-05': 99,
  }, { total: 0.000001, activeDays: 1, maxDate: '2025-03-03' }, { '2025-02-25': 0, '2025-03-03': 4 }),
  heat('one-saturday', '2024-02-03', '2024-02-03', { '2024-02-03': 0.5 },
    { total: 0.5, maxAmount: 0.5, activeDays: 1 }, { '2024-02-03': 4 }),
  heat('compact-labels', '2026-12-31', '2027-02-07', {},
    { monthLabels: [{ weekIndex: 1, year: 2027, month: 1 }, { weekIndex: 6, year: 2027, month: 2 }] }),
  heat('full-leap-year', '2024-01-01', '2024-12-31', { '2024-02-29': 5, '2024-12-31': 2 },
    { activeDays: 2, total: 7, maxDate: '2024-02-29' }),
];

function category(category_id, amount, parent = null, name = category_id, color = null) {
  return { category_id, cat_name: name === null ? null : String(name), cat_color: color,
    cat_parent_id: parent, cat_parent_name: parent === null ? null : String(parent), cat_parent_color: null, amount };
}

// Entries are [parent ID, child ID (null for the parent's direct spending), total].
const dashboards = [
  ['empty', [], []],
  ['ignore-invalid', [null, -1, '', 'bad', 'Infinity', 0].map((v) => category('a', v)), []],
  ['decimal-merge', [category('a', '0.1', 'p'), category('a', 0.2, 'p')], [['p', 'a', 0.3]]],
  ['uncategorized', [category(null, 0.5), category(null, '1.5')], [['__uncategorized__', null, 2]]],
  ['direct-after-leaves', [category('food', 100), category('tea', 1, 'food'), category('meal', 3, 'food')],
    [['food', 'meal', 3], ['food', 'tea', 1], ['food', null, 100]]],
  ['parent-total-order', [category('x', 5, 'a'), category('y', 3, 'b'), category('z', 4, 'b')],
    [['b', 'z', 4], ['b', 'y', 3], ['a', 'x', 5]]],
  ['stable-ties', [category('z', 1, 'p2'), category('a', 1, 'p2'), category('b', 2, 'p1')],
    [['p2', 'z', 1], ['p2', 'a', 1], ['p1', 'b', 2]]],
  ['normalized-ids', [category(11, 1, 2), category('11', 2, '2')], [['2', '11', 3]]],
  ['same-name', [category('a', 0.000001, 'p', '咖啡'), category('b', 1000000000, 'p', '咖啡')],
    [['p', 'b', 1000000000], ['p', 'a', 0.000001]]],
  ['missing-id', [category(null, 1, 'p', '甲'), category(null, 3, 'p', '乙'), category(null, 1, 'p', '甲')],
    [['p', '', 3], ['p', '', 2]]],
  ['first-metadata', [category('x', 1, 'p', '原名', '#123456'), category('x', 2, 'p', '新名', '#654321')],
    [['p', 'x', 3]]],
].map(([scenario, rows, expected]) => ({ fields: { scenario, rows }, expected }));

const groups = { 'savings-goal': goals, heatmap: heatmaps, dashboard: dashboards };
export const reportInputs = Object.fromEntries(Object.entries(groups).map(([name, cases]) =>
  [name, cases.map(({ fields }) => fields)]));

export function checkReports(name, rows) {
  const cases = groups[name];
  if (name === 'savings-goal') {
    for (const { out } of rows) {
      if (out.projectedCompletionDate !== null) {
        assert.match(out.projectedCompletionDate, /^\d{4}-\d{2}-\d{2}$/, 'projectedCompletionDate');
      }
    }
  }
  const named = rows.filter((row) => Object.hasOwn(row, 'scenario'));
  assert.deepEqual(named.map(({ out, ...fields }) => fields), reportInputs[name], name + ' boundary inputs');
  assert.ok(rows.length - named.length >= 2000, name + ' needs 2000 generated cases before boundary examples');
  for (const [i, { fields, expected, levels }] of cases.entries()) {
    const { out } = named[i];
    const label = name + '/' + fields.scenario;
    if (name === 'dashboard') {
      assert.deepEqual(out.map((n) => [n.parentId, n.categoryId, n.total]), expected, label);
      for (const n of out) assert.equal(n.isOtherGroup, n.categoryId === null, label);
      if (fields.scenario === 'first-metadata') {
        assert.partialDeepStrictEqual(out[0], { name: '原名', color: '#123456', parentColor: '#123456' }, label);
      }
      if (fields.scenario === 'missing-id') assert.deepEqual(out.map((n) => n.name), ['乙', '甲'], label);
      continue;
    }
    // Compare each selected field in full, including empty arrays and label order.
    for (const [key, value] of Object.entries(expected)) assert.deepEqual(out[key], value, label + '/' + key);
    if (name !== 'heatmap') continue;
    const cells = out.weeks.flat();
    const day = 86_400_000;
    const start = Date.parse(fields.from);
    const end = Date.parse(fields.to);
    const sunday = start - new Date(start).getUTCDay() * day;
    assert.equal(out.weeks.length, Math.ceil((end - sunday + day) / (7 * day)), label);
    for (const week of out.weeks) assert.equal(week.length, 7, label);
    for (const [index, cell] of cells.entries()) {
      const time = sunday + index * day;
      assert.equal(cell.date, new Date(time).toISOString().slice(0, 10), label);
      assert.equal(cell.weekday, index % 7, label);
      assert.equal(cell.inRange, time >= start && time <= end, label);
      if (!cell.inRange) assert.deepEqual([cell.amount, cell.level], [0, 0], label);
    }
    for (const [date, level] of Object.entries(levels)) {
      assert.equal(cells.find((c) => c.date === date)?.level, level, label);
    }
  }
}
