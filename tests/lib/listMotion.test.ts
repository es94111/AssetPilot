import assert from 'node:assert/strict';
import test from 'node:test';
import { freshOf, movesOf, type Place } from '@/lib/listMotion';

/** 一列 52 高。['t2', 9] 是 id 和修改時間；day: 開頭的是日期標題，不用標。 */
function places(rows: [string, number?][], { from = 0, group = '' } = {}) {
  return new Map(rows.map(([id, version = NaN], i): [string, Place] => [id, { top: from + i * 52, height: 52, group, version }]));
}
const before = places([['a', 3], ['b', 2], ['c', 1]]);

test('多一筆：標新的，下面的從原本的位置滑下來', () => {
  const now = places([['new', 9], ['a', 3], ['b', 2], ['c', 1]]);
  assert.deepEqual(freshOf(before, now), ['new']);
  assert.deepEqual([...movesOf(before, now, 900)], [['a', -52], ['b', -52], ['c', -52]]);
});

test('少一筆：下面的滑上來，從下一頁補上的舊交易不標', () => {
  const now = places([['a', 3], ['c', 1], ['old', 0.5]]);
  assert.deepEqual(freshOf(before, now), []);
  assert.deepEqual([...movesOf(before, now, 900)], [['c', 52]]);
});

test('改過的那一筆要標，位置沒變就不動', () => {
  const now = places([['a', 3], ['b', 8], ['c', 1]]);
  assert.deepEqual(freshOf(before, now), ['b']);
  assert.equal(movesOf(before, now, 900).size, 0);
});

test('變動的地方看不到時不動，交給瀏覽器維持捲動位置', () => {
  const above = places([['a', 3], ['b', 2]], { from: 100 });
  const now = new Map([['new', { top: -60, height: 52, group: '', version: 9 }], ...places([['a', 3], ['b', 2]], { from: 152 })]);
  assert.equal(movesOf(above, now, 900).size, 0);
});

test('整批匯入不標；重新排序超過四種位移就直接換', () => {
  const many = places([['w', 9], ['x', 9], ['y', 9], ['z', 9], ['a', 3], ['b', 2], ['c', 1]]);
  assert.deepEqual(freshOf(before, many), []);
  const list = places([['a'], ['b'], ['c'], ['d'], ['e'], ['f']]), turned = places([['f'], ['e'], ['d'], ['c'], ['b'], ['a']]);
  assert.equal(movesOf(list, turned, 900).size, 0);
  assert.deepEqual([...movesOf(list, places([['b'], ['a'], ['c'], ['d'], ['e'], ['f']]), 900)], [['b', 52], ['a', -52]]); // 上移一格照滑
});

test('一天一張卡：卡片整張動時，裡面的列不重複動；換到別天的不滑', () => {
  const day = (id: string, top: number): [string, Place] => [id, { top, height: 200, group: '', version: NaN }];
  const old = new Map([day('day:31', 0), ...places([['a', 3]], { group: 'day:31' }), day('day:30', 200), ...places([['b', 2]], { from: 200, group: 'day:30' })]);
  const now = new Map([day('day:31', 0), ...places([['new', 9], ['a', 3]], { group: 'day:31' }), day('day:30', 252), ...places([['b', 2]], { from: 252, group: 'day:30' })]);
  assert.deepEqual([...movesOf(old, now, 900)], [['a', -52], ['day:30', -52]]);
  const moved = new Map([day('day:31', 0), day('day:30', 200), ...places([['a', 8], ['b', 2]], { from: 200, group: 'day:30' })]);
  assert.deepEqual([...movesOf(old, moved, 900).keys()], ['b']);
  assert.deepEqual(freshOf(old, moved), ['a']);
});
