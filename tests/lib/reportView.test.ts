import assert from 'node:assert/strict';
import test from 'node:test';
import {
  categoryMoves, comparableTotal, dailyAverage, dailyPoints, defaultGrain, describeComparison, describeRange, groupCategories,
  insideOf, mainReason, monthlyPoints, periodRange, recordedAfter, stepRange, type Comparison, type ReportData,
} from '../../components/features/reports/model.ts';

const TODAY = '2026-12-24';
const node = (parentId: string, categoryId: string | null, total: number) => ({
  categoryId, name: categoryId ?? '（其他）', color: '#000000', parentId, parentName: `${parentId} 名稱`, parentColor: '#111111', total, isOtherGroup: categoryId === null,
});
const data = (more: Partial<ReportData>): ReportData => ({ categoryBreakdown: [], dailyMap: {}, monthlyMap: {}, total: 0, ...more });

test('每個期間代表哪幾天，還沒過完的也算到期末，和首頁相同', () => {
  assert.deepEqual(periodRange('thisMonth', TODAY), { from: '2026-12-01', to: '2026-12-31' });
  assert.deepEqual(periodRange('lastMonth', '2026-01-31'), { from: '2025-12-01', to: '2025-12-31' });
  assert.deepEqual(periodRange('last3', '2026-01-31'), { from: '2025-11-01', to: '2026-01-31' });
  assert.deepEqual(periodRange('last6', TODAY), { from: '2026-07-01', to: '2026-12-31' });
  assert.deepEqual(periodRange('thisYear', TODAY), { from: '2026-01-01', to: '2026-12-31' });
  assert.deepEqual(periodRange('custom', TODAY, '2026-02-01', '2026-02-28'), { from: '2026-02-01', to: '2026-02-28' });
  // 舊網址少一邊、日期不對、前後顛倒，都還是看得到東西。
  assert.deepEqual(periodRange('custom', TODAY, '', '2026-02-30'), { from: '2026-12-01', to: '2026-12-31' });
  assert.deepEqual(periodRange('custom', TODAY, '2026-03-05', '2026-03-01'), { from: '2026-03-01', to: '2026-03-05' });
});

test('往前往後看同樣長的一段，回到常用的期間就用它的名字', () => {
  const thisMonth = periodRange('thisMonth', TODAY);
  assert.deepEqual(stepRange('thisMonth', thisMonth, TODAY, -1), { period: 'lastMonth', from: '2026-11-01', to: '2026-11-30' });
  assert.deepEqual(stepRange('lastMonth', periodRange('lastMonth', TODAY), TODAY, 1), { period: 'thisMonth', ...thisMonth });
  assert.equal(stepRange('thisMonth', thisMonth, TODAY, 1), null);
  assert.deepEqual(stepRange('last3', periodRange('last3', TODAY), TODAY, -1), { period: 'custom', from: '2026-07-01', to: '2026-09-30' });
  assert.deepEqual(stepRange('custom', { from: '2026-07-01', to: '2026-09-30' }, TODAY, 1), { period: 'last3', ...periodRange('last3', TODAY) });
  // 年初的「今年」只有幾個月，往前仍然是整個去年。
  assert.deepEqual(stepRange('thisYear', periodRange('thisYear', '2026-03-10'), '2026-03-10', -1), { period: 'custom', from: '2025-01-01', to: '2025-12-31' });
  assert.deepEqual(stepRange('custom', { from: '2026-12-10', to: '2026-12-16' }, TODAY, 1), { period: 'custom', from: '2026-12-17', to: '2026-12-23' });
});

test('期間的說法', () => {
  assert.deepEqual(describeRange('thisMonth', periodRange('thisMonth', TODAY), TODAY), { id: 'month', vars: { month: 12 } });
  assert.deepEqual(describeRange('custom', { from: '2025-10-01', to: '2025-10-31' }, TODAY), { id: 'monthOfYear', vars: { year: 2025, month: 10 } });
  assert.deepEqual(describeRange('custom', { from: '2025-01-01', to: '2025-12-31' }, TODAY), { id: 'year', vars: { year: 2025 } });
  assert.deepEqual(describeRange('custom', { from: '2026-12-05', to: '2026-12-05' }, TODAY), { id: 'day', vars: { month: 12, day: 5 } });
  assert.equal(describeRange('custom', { from: '2026-12-02', to: '2026-12-20' }, TODAY).id, 'range');
});

test('比較的是哪一段，照伺服器回傳的日期寫', () => {
  const than = (range: [string, string], c: [string, string, string]) => describeComparison({ from: range[0], to: range[1] }, { from: c[0], to: c[1], through: c[2] }, TODAY);
  assert.equal(than(['2026-12-01', TODAY], ['2026-11-01', '2026-11-24', TODAY]).id, 'lastMonthSame');
  assert.deepEqual(than(['2026-11-01', '2026-11-30'], ['2026-10-01', '2026-10-31', '2026-11-30']), { id: 'month', vars: { month: 10 } });
  assert.deepEqual(than(['2026-10-01', '2026-10-15'], ['2026-09-01', '2026-09-15', '2026-10-15']), { id: 'monthSame', vars: { month: 9 } });
  assert.equal(than(['2026-01-01', TODAY], ['2025-01-01', '2025-12-24', TODAY]).id, 'lastYearSame');
  assert.deepEqual(than(['2025-01-01', '2025-12-31'], ['2024-01-01', '2024-12-31', '2025-12-31']), { id: 'year', vars: { year: 2024 } });
  // 一月和十二月比，不要寫成去年。
  assert.deepEqual(than(['2026-01-01', '2026-01-31'], ['2025-12-01', '2025-12-31', '2026-01-31']), { id: 'month', vars: { month: 12 } });
  assert.deepEqual(than(['2026-07-01', '2026-09-30'], ['2026-04-01', '2026-06-30', '2026-09-30']), { id: 'months', vars: { count: 3 } });
  // 還沒過完的近 3 個月，和前 3 個月的同一段日期比。
  assert.deepEqual(than(['2026-10-01', TODAY], ['2026-07-01', '2026-09-24', TODAY]), { id: 'monthsSame', vars: { count: 3 } });
  assert.deepEqual(than(['2026-12-10', '2026-12-16'], ['2026-12-03', '2026-12-09', '2026-12-16']), { id: 'days', vars: { count: 7 } });
});

test('每日的點：這個月畫到月底，還沒到的日子不當成 0', () => {
  const points = dailyPoints({ '2026-12-05': 100, '2026-12-28': 50 }, periodRange('thisMonth', TODAY), TODAY);
  assert.equal(points.ids.length, 31);
  assert.equal(points.values[4], 100);
  assert.equal(points.values[23], 0);
  assert.equal(points.values[24], null);
  assert.equal(points.values[27], 50, '預先記好的照樣看得到');
  assert.equal(dailyPoints({}, { from: '2026-12-01', to: '2026-12-10' }, TODAY).ids.length, 10);
  assert.deepEqual(monthlyPoints({ '2026-11': 9 }, { from: '2026-10-01', to: '2027-01-31' }, TODAY), { ids: ['2026-10', '2026-11', '2026-12', '2027-01'], values: [0, 9, 0, null] });
  // 年初的「今年」：每日只畫到這個月底，不會拖著三百多天的空白；有先記到三月的就畫到三月底。
  const january = periodRange('thisYear', '2026-01-20');
  assert.equal(dailyPoints({}, january, '2026-01-20').ids.at(-1), '2026-01-31');
  assert.equal(dailyPoints({ '2026-03-05': 1 }, january, '2026-01-20').ids.at(-1), '2026-03-31');
  assert.equal(monthlyPoints({}, january, '2026-01-20').ids.length, 12);
  assert.equal(defaultGrain(january, '2026-01-20'), 'day');
  assert.equal(defaultGrain(periodRange('thisYear', TODAY), TODAY), 'month');
  assert.equal(defaultGrain(periodRange('last3', TODAY), TODAY), 'month');
  assert.equal(defaultGrain({ from: '2027-01-01', to: '2027-06-30' }, TODAY), 'month');
});

test('平均每天只算過去的日子', () => {
  const report = data({ total: 340, dailyMap: { '2026-12-01': 240, '2026-12-28': 100 } });
  assert.equal(dailyAverage(report, { from: '2026-12-01', to: '2026-12-31' }, TODAY), 10);
  assert.equal(dailyAverage(report, { from: '2027-01-01', to: '2027-01-31' }, TODAY), null);
});

test('子分類併成父分類，由大到小', () => {
  const groups = groupCategories([node('food', 'lunch', 100), node('home', 'rent', 500), node('food', null, 450.1), node('food', 'zero', 0)]);
  assert.deepEqual(groups.map(({ id, total }) => [id, total]), [['food', 550.1], ['home', 500]]);
  assert.deepEqual(groups[0].children.map(({ name, direct }) => [name, direct]), [['（其他）', true], ['lunch', false]]);
});

test('「其他」裡面有什麼：寫得出子分類，結論說的那一項排第一個', () => {
  const other = (child: string | null, total: number) => ({ ...node('misc', child, total), parentName: '其他' });
  const groups = groupCategories([other('雜項', 900), other('禮金/紅包', 700), other(null, 5000), node('pet', '飼料', 800), node('gym', '會費', 300)]);
  assert.deepEqual(insideOf(groups), ['雜項', 'pet 名稱', '禮金/紅包'], '最多三個，由大到小；直接記在其他的說不出是什麼，不寫');
  assert.deepEqual(insideOf(groups, '禮金/紅包'), ['禮金/紅包', '雜項', 'pet 名稱']);
  assert.deepEqual(insideOf(groups, '這一段沒有的'), ['雜項', 'pet 名稱', '禮金/紅包']);
});

test('增減用同樣長的一段比，說得出主要是哪一類', () => {
  const comparison: Comparison = { from: '2026-11-01', to: '2026-11-24', through: TODAY, total: 700, categories: [node('home', 'rent', 300), node('trip', 'hotel', 300), node('trip', null, 100)] };
  const moves = categoryMoves([node('home', 'rent', 500), node('food', 'lunch', 550)], comparison);
  assert.deepEqual(moves.map(({ id, change }) => [id, change]), [['food', 550], ['trip', -400], ['home', 200]]);
  assert.equal(mainReason(350, moves), 'food 名稱');
  assert.equal(mainReason(-50, moves), 'trip 名稱');
  assert.equal(mainReason(5000, moves), null, '占不到三成就不說是它造成的');
  // 變化最大的是「其他」時，說裡面的那一項，不能換成變化比較小的那一類。
  const compare = (categories: Comparison['categories']): Comparison => ({ ...comparison, categories });
  const other = (child: string | null, total: number) => ({ ...node('misc', child, total), parentName: '其他' });
  const gift = categoryMoves([other('紅包', 2400), other('雜項', 100), node('home', '房租', 1850)], compare([other('雜項', 90), node('home', '房租', 0)]));
  assert.deepEqual([gift[0].name, gift[0].change, gift[0].child], ['其他', 2410, '紅包']);
  assert.equal(mainReason(4260, gift), '紅包');
  assert.equal(mainReason(2400, categoryMoves([other(null, 2400), node('home', '房租', 1850)], compare([]))), null, '直接記在其他，說不出是什麼');
  const report = data({ total: 1150, dailyMap: { '2026-12-01': 1050, '2026-12-28': 100 } });
  const range = { from: '2026-12-01', to: '2026-12-31' };
  assert.equal(comparableTotal(report, range, TODAY), 1050);
  assert.equal(recordedAfter(report, range, TODAY), true);
  assert.equal(recordedAfter(report, { from: '2026-12-01', to: TODAY }, TODAY), false);
});
