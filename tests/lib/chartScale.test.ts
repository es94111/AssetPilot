import assert from 'node:assert/strict';
import test from 'node:test';
import {
  crosses, dateTicks, linePath, lonely, monotonePath, monthCells, niceTicks, overlaps, placeLabels, rankLevels, runs, scale, textWidth, thin, topSegments, weekColumns,
  type Gap, type Point,
} from '../../lib/chartScale.ts';

test('刻度只用 1、2、2.5、5 的倍數，而且包住全部資料', () => {
  assert.deepEqual(niceTicks(0, 45000, { zero: true, count: 3 }), [0, 20000, 40000, 60000]);
  assert.deepEqual(niceTicks(0, 92000, { zero: true }), [0, 25000, 50000, 75000, 100000]);
  assert.deepEqual(niceTicks(-31000, 33263, { zero: true }), [-40000, -20000, 0, 20000, 40000]);
  for (const [low, high] of [[1030, 1465], [0.0012, 0.0191], [-3, 17], [1398200, 1859344], [742444200, 987311664]]) {
    const ticks = niceTicks(low, high), step = ticks[1] - ticks[0], lead = Number((step / 10 ** Math.floor(Math.log10(step) + 1e-9)).toPrecision(6));
    assert.ok([1, 2, 2.5, 5].includes(lead), `${low}～${high} 的間距是 ${step}`);
    assert.ok(ticks[0] <= low && ticks[ticks.length - 1] >= high);
    assert.ok(ticks.length >= 3 && ticks.length <= 7);
  }
});

test('刻度的極端情況：全部相同、全部是 0、不是數字、台幣不出現小數', () => {
  assert.ok(niceTicks(500, 500)[0] < 500 && niceTicks(500, 500).at(-1)! > 500);
  assert.deepEqual(niceTicks(0, 0, { zero: true, integer: true }), [0, 1]);
  assert.deepEqual(niceTicks(NaN, 5), [0, 1]);
  assert.ok(niceTicks(0, 3, { zero: true, integer: true }).every(Number.isInteger));
  assert.ok(niceTicks(0, 9, { zero: true, integer: true }).every(Number.isInteger));
  assert.deepEqual(niceTicks(0.1, 0.3, { count: 2 }), [0.1, 0.2, 0.3], '沒有 0.30000000000000004');
});

test('比例尺：方向可以反過來，範圍是 0 時放中間', () => {
  const y = scale(0, 100, 200, 0);
  assert.equal(y(0), 200); assert.equal(y(100), 0); assert.equal(y(25), 150);
  assert.equal(scale(5, 5, 0, 80)(5), 40);
});

test('日期刻度：短期間用日、長期間對齊月初與年初，不超過上限', () => {
  assert.deepEqual(dateTicks('2026-12-24', '2026-12-24'), [{ date: '2026-12-24', unit: 'day' }]);
  assert.equal(dateTicks('2026-12-01', '2026-12-24', 5).at(-1)!.date, '2026-12-24');
  assert.deepEqual(dateTicks('2026-01-31', '2026-12-24', 6).map((t) => t.date.slice(5)), ['03-01', '05-01', '07-01', '09-01', '11-01']);
  assert.deepEqual(dateTicks('2018-03-10', '2026-12-24', 5).map((t) => t.unit), Array(4).fill('year'));
  for (const max of [2, 3, 4, 6]) for (const from of ['2026-11-30', '2026-06-01', '2025-01-15', '2010-01-01']) assert.ok(dateTicks(from, '2026-12-24', max).length <= max, `${from} 最多 ${max}`);
});

test('缺資料的地方線會斷開，單獨一點另外畫', () => {
  const points: Gap[] = [[0, 0], [1, 1], null, [3, 3], null, null, [6, 6], [7, 7]];
  assert.equal(runs(points).length, 3);
  assert.equal(linePath(points), 'M0.00 0.00L1.00 1.00M6.00 6.00L7.00 7.00');
  assert.deepEqual(lonely(points), [[3, 3]]);
  assert.equal(linePath([null, null]), ''); assert.equal(linePath([]), '');
});

test('航線的曲線通過每個點，兩點之間不超出真實數字', () => {
  const points: Point[] = [[0, 100], [10, 40], [20, 40], [30, 39], [40, 5], [50, 5]];
  const path = monotonePath(points), numbers = path.match(/-?\d+\.\d+/g)!.map(Number);
  for (const [x, y] of points) assert.ok(path.includes(`${x.toFixed(2)} ${y.toFixed(2)}`));
  const ys = numbers.filter((_, i) => i % 2 === 1);
  assert.ok(Math.min(...ys) >= 5 && Math.max(...ys) <= 100);
  // 平的那一段，控制點也要是平的。
  assert.match(path, /C13\.33 40\.00 16\.67 40\.00 20\.00 40\.00/);
  assert.equal(monotonePath([[0, 0]]), ''); assert.equal(monotonePath([]), '');
});

test('抽樣保留頭尾、最高、最低與缺資料的位置', () => {
  const points: Gap[] = Array.from({ length: 5000 }, (_, i) => (i === 2500 ? null : [i, Math.sin(i / 50) * 10]));
  points[1234] = [1234, 999]; points[4321] = [4321, -999];
  const out = thin(points, 400);
  assert.ok(out.length <= 550);
  assert.deepEqual(out[0], points[0]); assert.deepEqual(out.at(-1), points.at(-1));
  assert.ok(out.some((p) => p?.[1] === 999) && out.some((p) => p?.[1] === -999) && out.includes(null));
  assert.deepEqual(out.filter((p) => p).map((p) => p![0]), out.filter((p) => p).map((p) => p![0]).toSorted((a, b) => a - b));
  assert.equal(thin(points.slice(0, 100)).length, 100);
});

test('標籤：重要的先放，會壓到線、方塊、其他標籤或超出範圍就換位置，都不行就省略', () => {
  const bounds = { x: 0, y: 0, w: 100, h: 100 }, at = (x: number, y: number) => ({ x, y, w: 40, h: 10 });
  const placed = placeLabels([
    { id: 'a', spots: [at(80, 0), at(10, 10)] }, { id: 'b', spots: [at(20, 12), at(10, 30)] }, { id: 'c', spots: [at(10, 48)] }, { id: 'd', spots: [at(50, 80)] },
  ], { bounds, lines: [[[0, 53], [100, 53]]], blocks: [{ x: 60, y: 75, w: 10, h: 10 }] });
  assert.deepEqual([...placed].map(([id, b]) => [id, b.y]), [['a', 10], ['b', 30]]);
  assert.ok(crosses([0, 0], [100, 100], at(40, 45)) && !crosses([0, 0], [100, 0], at(40, 45)) && !crosses([0, 50], [30, 50], at(40, 45)));
  assert.ok(overlaps(at(0, 0), at(39, 9)) && !overlaps(at(0, 0), at(41, 0)) && overlaps(at(0, 0), at(41, 0), 4));
  assert.ok(textWidth('還能花', 13) >= 39 && textWidth('1,859,344', 13) > textWidth('185.9 萬', 13));
});

test('每日消費分五級：依排名，房租不會讓其他天變白，同樣金額同一級', () => {
  const levels = rankLevels([18185, 100, 200, 300, 400, 0, null, undefined, -5]);
  assert.deepEqual(levels, [5, 1, 2, 3, 4, 0, 0, 0, 0]);
  const same = rankLevels([50, 50, 50, 50, 3000]);
  assert.equal(new Set(same.slice(0, 4)).size, 1); assert.equal(same[4], 5);
  assert.deepEqual(rankLevels([80, 80, 80]), [3, 3, 3], '每天都一樣就放中間');
  assert.deepEqual(rankLevels([]), []); assert.deepEqual(rankLevels([0, 0]), [0, 0]);
  const many = Array.from({ length: 30 }, (_, i) => (i + 1) * 10), sorted = rankLevels(many);
  assert.deepEqual(sorted, sorted.toSorted((a, b) => a - b));
  assert.deepEqual([1, 2, 3, 4, 5].map((l) => sorted.filter((v) => v === l).length), [6, 6, 6, 6, 6]);
});

test('月曆與週格：星期對得上，閏年與跨年正確', () => {
  assert.equal(monthCells('2026-12').indexOf('2026-12-01'), 1, '2026/12/1 是週二');
  assert.equal(monthCells('2026-12', 0).indexOf('2026-12-01'), 2);
  assert.equal(monthCells('2024-02').at(-1), '2024-02-29');
  const weeks = weekColumns('2026-01-01', '2026-12-31');
  assert.equal(weeks.flat().filter(Boolean).length, 365);
  assert.deepEqual(weeks[0], [null, null, null, '2026-01-01', '2026-01-02', '2026-01-03', '2026-01-04']);
  assert.equal(weeks.at(-1)![3], '2026-12-31'); assert.ok(weeks.every((w) => w.length === 7));
});

test('分類：前五名加其他，小於 2% 併入，撞色換色，只有一類時不併', () => {
  const palette = ['c1', 'c2', 'c3', 'c4', 'c5', 'c6'], options = { palette, otherColor: 'gray' };
  const item = (id: string, amount: number, color = 'c1') => ({ id, name: id, amount, color });
  const out = topSegments([item('f', 40, 'c6'), item('a', 500), item('b', 200), item('c', 100, 'c2'), item('d', 90, 'c3'), item('e', 60, 'c4'), item('g', 10, 'c5'), item('x', -5), item('y', 0)], options);
  assert.deepEqual(out.map((s) => s.id), ['a', 'b', 'c', 'd', 'e', 'other']);
  assert.deepEqual(out.map((s) => s.color), ['c1', 'c5', 'c2', 'c3', 'c4', 'gray']);
  assert.deepEqual(out.at(-1)!.merged.map((m) => m.id), ['f', 'g']);
  assert.ok(Math.abs(out.reduce((sum, s) => sum + s.share, 0) - 1) < 1e-9);
  assert.deepEqual(topSegments([item('a', 970), item('b', 15, 'c2'), item('c', 15, 'c3')], options).map((s) => s.id), ['a', 'other']);
  assert.deepEqual(topSegments([item('a', 990), item('b', 10, 'c2')], options).map((s) => s.id), ['a', 'b'], '只有一個要併就直接寫名字');
  // 本來就叫「其他」的分類不和前五名並列，免得同時出現「其他」和「其他 2 類」。
  const gray = topSegments([item('a', 500), item('misc', 300, 'gray'), item('b', 100, 'c2'), item('c', 5, 'c3')], { ...options, otherColor: 'gray' });
  assert.deepEqual(gray.map((s) => [s.id, s.amount, s.merged.length]), [['a', 500, 0], ['b', 100, 0], ['other', 305, 2]]);
  assert.deepEqual(topSegments([item('misc', 300, 'gray'), item('a', 100)], { ...options, otherColor: 'gray' }).map((s) => s.id), ['a', 'misc']);
  assert.deepEqual(topSegments([item('a', 5)], options)[0].share, 1);
  assert.deepEqual(topSegments([], options), []);
});
