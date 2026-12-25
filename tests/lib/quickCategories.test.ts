// tests/lib/quickCategories.test.ts — 記一筆的兩排分類，規則和手機 App 相同
import assert from 'node:assert/strict';
import test from 'node:test';
import { arrangeCategories, buildHabits, selectableCategories, type HabitRow } from '@/lib/quickCategories';

const TODAY = '2026-12-24';
const TZ = 'Asia/Taipei';
const names = ['水電', '早餐', '午餐', '晚餐', '咖啡', '捷運', '房租', '衣服', '看病', '電影', '禮物', '加油'];
const categories = [
  { id: 'food', name: '餐飲', type: 'expense', parentId: null },
  ...names.map((name) => ({ id: name, name, type: 'expense', parentId: 'food' })),
  { id: '薪水', name: '薪水', type: 'income', parentId: 'pay' },
  { id: '獎金', name: '獎金', type: 'income', parentId: 'pay' },
];
const row = (categoryId: string, date: string, time = '08:00', extra: Partial<HabitRow> = {}): HabitRow =>
  ({ type: 'expense', categoryId, date, accountId: '錢包', createdAt: Date.parse(`${date}T${time}:00+08:00`), ...extra });
const many = (count: number, make: (index: number) => HabitRow) => Array.from({ length: count }, (_, index) => make(index));
const day = (ago: number) => new Date(Date.parse(`${TODAY}T00:00:00Z`) - ago * 86400_000).toISOString().slice(0, 10);

test('不到 20 筆時用預設：先放常用的，其餘照清單順序', () => {
  const habits = buildHabits(many(19, (index) => row('電影', day(index))), TODAY, TZ);
  const out = arrangeCategories(habits, 'expense', categories, 480);
  assert.deepEqual(out.now, ['早餐', '午餐', '晚餐', '咖啡', '捷運']);
  assert.deepEqual(out.fixed, ['加油', '水電', '房租', '衣服', '看病']);
  assert.equal(out.personal, false);
  assert.deepEqual(arrangeCategories(null, 'income', categories, 480).now, ['薪水', '獎金']);
});

test('第二排是用最多的五個，第一排是這個時間常用的，兩排不重複', () => {
  const rows = [
    ...['早餐', '午餐', '晚餐', '捷運', '加油'].flatMap((name) => many(10, (index) => row(name, day(index), '12:30'))),
    ...many(4, (index) => row('咖啡', day(index), '08:10')),
    ...many(6, (index) => row('電影', day(index), '21:00')),
  ];
  const habits = buildHabits(rows, TODAY, TZ);
  const morning = arrangeCategories(habits, 'expense', categories, 8 * 60);
  const night = arrangeCategories(habits, 'expense', categories, 21 * 60);
  assert.deepEqual([...morning.fixed].sort(), ['早餐', '午餐', '晚餐', '捷運', '加油'].sort());
  assert.equal(morning.now[0], '咖啡');
  assert.equal(night.now[0], '電影');
  assert.deepEqual(morning.fixed, night.fixed, '第二排不隨時間變動');
  assert.equal(new Set([...morning.now, ...morning.fixed]).size, 10);
  assert.equal(morning.likely[0], '咖啡');
});

test('時段跨過午夜也算；事後補記的不算時段', () => {
  const rows = [
    ...many(20, (index) => row('房租', day(index), '15:00')),
    ...many(3, (index) => row('禮物', day(index), '23:40')),
    // 昨天的帳今天才補，建立時間不代表消費時間
    ...many(9, (index) => row('看病', day(index + 1), '00:20', { createdAt: Date.parse(`${day(index)}T00:20:00+08:00`) })),
  ];
  const habits = buildHabits(rows, TODAY, TZ);
  assert.equal(habits.uses['看病']!.total, 18);
  assert.deepEqual(habits.uses['看病']!.slots, {});
  assert.ok(habits.uses['禮物']!.slots[47]);
});

test('時段用帳本的時區', () => {
  const habits = buildHabits([row('早餐', TODAY, '07:30')], TODAY, TZ);
  assert.deepEqual(habits.uses['早餐']!.slots, { 15: 2 });
});

test('30 天內的權重加倍；未來、手續費、固定收支、轉帳、沒分類的都不算', () => {
  const habits = buildHabits([
    row('早餐', day(1)), row('早餐', day(60)),
    row('午餐', '2026-12-25'),
    row('午餐', day(1), '08:00', { isFxFee: true }),
    row('午餐', day(1), '08:00', { sourceRecurringId: 'r' }),
    row('午餐', day(1), '08:00', { type: 'transfer_out' }),
    row('', day(1)),
  ], TODAY, TZ);
  assert.deepEqual(Object.keys(habits.uses), ['早餐']);
  assert.equal(habits.uses['早餐']!.total, 3);
  assert.equal(habits.samples.expense, 2);
});

test('每個分類記住最近一次的帳戶，和資料的順序無關', () => {
  const rows = [
    row('早餐', day(3), '08:00', { accountId: '信用卡' }),
    row('早餐', day(1), '08:00', { accountId: '悠遊卡' }),
    row('晚餐', day(0), '19:00', { accountId: '現金' }),
    row('早餐', day(2), '08:00', { accountId: '銀行' }),
  ];
  const habits = buildHabits(rows, TODAY, TZ);
  assert.equal(habits.uses['早餐']!.account, '悠遊卡');
  assert.equal(habits.account, '現金');
});

test('固定的那一排同一個月不變，下個月才重排；分類刪掉就補別的', () => {
  const first = buildHabits(many(20, () => row('水電', day(1))), TODAY, TZ);
  assert.deepEqual(first.pinned.expense, ['水電']);
  const later = [...many(20, () => row('水電', day(1))), ...many(30, () => row('衣服', day(0)))];
  assert.deepEqual(buildHabits(later, TODAY, TZ, first).pinned.expense, ['水電']);
  assert.equal(buildHabits(later, '2027-01-02', TZ, first).pinned.expense?.[0], '衣服');
  const left = categories.filter((category) => category.id !== '水電');
  const out = arrangeCategories(first, 'expense', left, 480);
  assert.equal(out.fixed.length, 5);
  assert.ok(!out.fixed.includes('水電'));
});

test('只有子分類可以選', () => {
  assert.ok(!selectableCategories(categories, 'expense').some((category) => category.id === 'food'));
});

test('存起來的習慣沒有金額與備註', () => {
  const text = JSON.stringify(buildHabits([{ ...row('早餐', TODAY), amount: 4321, note: '秘密' } as HabitRow], TODAY, TZ));
  assert.ok(!text.includes('4321') && !text.includes('秘密'));
});
