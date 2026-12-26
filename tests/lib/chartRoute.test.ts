import assert from 'node:assert/strict';
import test from 'node:test';
import { previousName, routeLayout, routeModel, type RouteInput, type RouteText } from '../../lib/chartRoute.ts';
import { crosses, overlaps } from '../../lib/chartScale.ts';
import { placeClouds, STARS } from '../../lib/skyArt.ts';

const daily = [18185, 342, 268, 1215, 2640, 486, 219, 870, 305, 1790, 254, 1866, 640, 233, 318, 841, 276, 1034, 912, 655, 454, 616, 512, 306];
const base: RouteInput = { days: 31, daily, previousDaily: daily, budget: { total: 45000, fixedLeft: 2499 }, current: true };
const text: RouteText = { budget: '預算 45,000', over: '超出 1,200', today: '今天', versus: '比上月同期少花 1,243', previous: '上月', day: (d) => `${d} 日`, tick: (v) => `${v / 10000} 萬` };
const size = { width: 749, height: 196, head: 32, plane: 38, zoom: 1, compact: false };

test('預算內：累計正確，點線從今天接到月底，終點剛好是預算', () => {
  const m = routeModel({ ...base, planned: [{ day: 27, amount: 699 }, { day: 30, amount: 1800 }] });
  assert.equal(m.spent, 35237); assert.equal(m.today, 24); assert.equal(m.status, 'ok'); assert.equal(m.budget!.left, 7264); assert.equal(m.top, 45000);
  assert.deepEqual([m.plan[0].day, m.plan[0].value], [24, 35237]);
  assert.equal(m.plan.at(-1)!.day, 31); assert.ok(Math.abs(m.plan.at(-1)!.value - 45000) < 1e-6);
  // 固定支出放在扣款日，那天跳得比較多。
  const jump = (day: number) => m.plan.find((d) => d.day === day)!.value - m.plan.find((d) => d.day === day - 1)!.value;
  assert.ok(Math.abs(jump(30) - jump(29) - 1800) < 1e-6 && Math.abs(jump(27) - jump(26) - 699) < 1e-6);
  const even = routeModel(base).plan;
  assert.ok(Math.abs(even.at(-1)!.value - 45000) < 1e-6, '不知道扣款日就平均分配，終點不變');
});

test('固定支出的日期不合理或金額對不上時，終點仍然是預算', () => {
  for (const planned of [[{ day: 3, amount: 9999 }], [{ day: 40, amount: 100 }], [{ day: 24, amount: 2499 }], []]) {
    const plan = routeModel({ ...base, planned }).plan;
    assert.ok(Math.abs(plan.at(-1)!.value - 45000) < 1e-6);
    assert.ok(plan.every((d, i) => i === 0 || d.value >= plan[i - 1].value));
  }
});

test('虛線的名稱：本月寫「上月」，過去的月份寫幾月', () => {
  const t = (key: string, values?: Record<string, number>) => (key === 'ui.chart.month' ? `${values!.month} 月` : key === 'ui.route.previous' ? '上月' : key);
  assert.deepEqual([previousName(t, 12, true), previousName(t, 11, false), previousName(t, 1, false)], ['上月', '10 月', '12 月']);
});

test('超出的三種狀態與超出多少', () => {
  const over = routeModel({ ...base, budget: { total: 32000, fixedLeft: 2499 } });
  assert.deepEqual([over.status, over.excess], ['over', 3237]); assert.equal(over.plan.at(-1)!.value, 35237 + 2499); assert.ok(over.top > 37736);
  const tight = routeModel({ ...base, budget: { total: 36500, fixedLeft: 2499 } });
  assert.deepEqual([tight.status, tight.excess], ['tight', 1236]);
  const exact = routeModel({ ...base, budget: { total: 37736, fixedLeft: 2499 } });
  assert.deepEqual([exact.status, exact.excess], ['ok', 0]);
  // 先記好的未來支出也算進去，和主數字相同：到今天 35,237，另外先記了 5,000。
  const later = (total: number) => { const m = routeModel({ ...base, budget: { total, fixedLeft: 1200 }, later: 5000 }); return [m.status, m.excess, m.spent, m.plan.at(-1)!.value]; };
  assert.deepEqual(later(30000), ['over', 10237, 35237, 41437]);
  assert.deepEqual(later(40000), ['over', 237, 35237, 41437]);
  assert.deepEqual(later(41000), ['tight', 437, 35237, 41437]);
  assert.deepEqual(later(45000), ['ok', 0, 35237, 45000]);
});

test('資料很少：1 號、完全沒有花錢、沒有上個月、沒有預算、最後一天、過去的月份', () => {
  const first = routeModel({ ...base, daily: [18185] });
  assert.deepEqual(first.flown, [{ day: 0, value: 0 }, { day: 1, value: 18185 }]); assert.equal(first.plan.length, 31);
  assert.deepEqual(routeModel({ ...base, daily: [] }).flown.at(-1), { day: 1, value: 0 });
  assert.deepEqual(routeModel({ ...base, previousDaily: [] }).previous, []); assert.deepEqual(routeModel({ ...base, previousDaily: [0, 0] }).previous, []);
  const free = routeModel({ ...base, budget: null, daily: [0], previousDaily: [] });
  assert.deepEqual([free.status, free.plan.length, free.top], ['none', 0, 1]);
  assert.deepEqual(routeModel({ ...base, daily: Array(31).fill(100) }).plan, []);
  const past = routeModel({ ...base, days: 30, daily: Array(30).fill(1000), current: false });
  assert.deepEqual([past.plan.length, past.budget!.fixedLeft, past.status], [0, 0, 'ok']);
  // 上個月比較長，只畫到這個月的天數。
  assert.equal(routeModel({ ...base, days: 28, daily: [1], previousDaily: Array(31).fill(1) }).previous.at(-1)!.day, 28);
});

test('座標：同寬對齊，飛機在今天、順著斜度，終點貼著最上緣', () => {
  const l = routeLayout(routeModel(base), size, text, [20000, 40000]);
  assert.equal(l.plane!.x, (24 / 31) * 749); assert.equal(l.goal!.y, 32); assert.equal(l.ground, 228); assert.equal(l.budgetY, null);
  assert.ok(l.plane!.tilt < 0 && l.plane!.tilt > -32, '往上飛');
  assert.deepEqual(l.flown[0], [0, 228]);
  assert.deepEqual(l.labels.map((v) => v.id).sort(), ['budget', 'day15', 'day8', 'last', 'previous', 'tick0', 'tick1', 'today']);
  const steep = routeLayout(routeModel({ ...base, budget: null, daily: [1, 2, 90000] }), size, text);
  assert.equal(steep.plane!.tilt, -32, '一天花很多也不會垂直往上');
  const ground = routeLayout(routeModel({ ...base, daily: [0] }), size, text);
  assert.ok(ground.plane!.y < ground.ground - 10, '沒有花錢時停在跑道上，不會埋進長條');
  assert.equal(routeLayout(routeModel({ ...base, current: false }), size, text).plane, null);
});

test('各種寬度、字級、金額：標籤不互相重疊、不壓到線、不超出範圍', () => {
  const inputs: RouteInput[] = [
    base, { ...base, daily: [18185] }, { ...base, daily: [0] }, { ...base, budget: null }, { ...base, budget: { total: 32000, fixedLeft: 2499 } }, { ...base, budget: { total: 36500, fixedLeft: 2499 } },
    { ...base, budget: { total: 15000, fixedLeft: 0 }, daily: daily.slice(0, 4) }, { ...base, daily: [...daily, 1, 2, 3, 4, 5, 6, 7] }, { ...base, current: false, budget: { total: 30000, fixedLeft: 0 } },
    { ...base, daily: [...Array(19).fill(400), 24000] }, { ...base, budget: { total: 456_789_000, fixedLeft: 0 }, daily: daily.map((v) => v * 9000) },
  ];
  const long: RouteText = { ...text, budget: '預算 456,789,000', over: '預計超出 123,456,789', versus: '比上月同期少花 14,832,048' };
  for (const input of inputs) for (const width of [296, 328, 400, 749, 1100]) for (const zoom of [1, 1.5, 2]) for (const words of [text, long]) {
    const compact = width < 600, model = routeModel(input), h = (compact ? 114 : 176) + (zoom - 1) * 72, head = 18 * zoom + 14;
    const l = routeLayout(model, { width, height: h, head, plane: 34, zoom, compact }, words, [20000, 40000]);
    const name = JSON.stringify({ width, zoom, status: model.status, today: model.today });
    for (const [i, a] of l.labels.entries()) {
      assert.ok(a.box.x >= -2 && a.box.x + a.box.w <= width + 2 && a.box.y >= -1 && a.box.y + a.box.h <= l.ground + 1, `${a.id} 超出範圍 ${name}`);
      for (const b of l.labels.slice(i + 1)) assert.ok(!overlaps(a.box, b.box), `${a.id} 和 ${b.id} 重疊 ${name}`);
      for (const line of [l.flown, l.previous, l.plan]) for (let k = 1; k < line.length; k += 1) assert.ok(!crosses(line[k - 1], line[k], a.box), `${a.id} 壓到線 ${name}`);
    }
  }
});

test('天空每次都一樣，雲不壓到文字', () => {
  assert.equal(STARS.length, 150); assert.ok(STARS.every((s) => s.x >= 0 && s.x <= 1 && s.y >= 0 && s.y <= 0.8));
  const number = { x: 16, y: 110, w: 180, h: 60 };
  assert.ok(placeClouds(360, [number], 260).length > 0);
  for (const cloud of placeClouds(360, [number], 260)) assert.ok(cloud.x - cloud.half * 0.9 > 196 || cloud.y + 20 < 110 || cloud.y - 20 > 170);
  assert.deepEqual(placeClouds(360, [{ x: 0, y: 0, w: 360, h: 400 }], 400), [], '沒有空位就不放');
});
