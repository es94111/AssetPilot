import assert from 'node:assert/strict';
import test from 'node:test';
import { buildBoard, monthList, written } from '../../components/features/info-board/model.ts';
import { blankMonthsAfter, isFutureMonthIndex, visibleThroughMonthIndexForToday } from '../../lib/fullMoonInfoBoardCutoff.ts';
import type { FullMoonInfoBoardData } from '../../types/api.ts';

const months = (...values: number[]) => [...values, ...Array<number>(12 - values.length).fill(0)];
const data: FullMoonInfoBoardData = {
  year: 2026, visibleThroughMonthIndex: 2, hasRecordedData: true, incompleteMonths: [0], pricesPending: false,
  sections: [
    { title: '資產市值', totalLabel: '資產總計', totalMode: 'change', tone: 'asset', rows: [{ group: '銀行', item: '薪轉戶', values: months(1000, 1500, 1200) }, { group: '銀行', item: '預備金', values: months(500, 500, 500) }] },
    { title: '收入', totalLabel: '收入總計', totalMode: 'sum', tone: 'income', rows: [{ group: '薪資', item: '月薪', values: months(900, 0, 1000) }, { group: '', item: '現金股利', values: months(100, 0, 0) }] },
    { title: '負債', totalLabel: '負債總計', totalMode: 'sum', tone: 'debt', rows: [{ group: '信用卡', item: '現金回饋卡', values: months(300, 200, 100) }] },
    { title: '支出', totalLabel: '支出總計', totalMode: 'sum', tone: 'expense', rows: [
      { group: '餐飲', item: '午餐', values: months(300, 100, 200) }, { group: '', item: '餐飲', values: months(0, 0, 200) }, { group: '投資', item: '基金', values: months(200, 0, 0), tone: 'investment' },
    ] },
  ],
};

test('今天所在的月份以後都算還沒到', () => {
  assert.equal(visibleThroughMonthIndexForToday('2026-07-07'), 6);
  assert.equal(visibleThroughMonthIndexForToday('2026-01-01'), 0);
  assert.equal(visibleThroughMonthIndexForToday('bad-date'), 11);
  assert.deepEqual(blankMonthsAfter([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12], 6), [1, 2, 3, 4, 5, 6, 7, 0, 0, 0, 0, 0]);
  assert.equal(isFutureMonthIndex(6, 6), false);
  assert.equal(isFutureMonthIndex(7, 6), true);
});

test('連在一起的月份寫成一段', () => {
  assert.equal(monthList([0]), '1 月');
  assert.equal(monthList([0, 1]), '1、2 月');
  assert.equal(monthList([0, 1, 2, 5, 9, 10]), '1～3、6、10、11 月');
  assert.deepEqual(buildBoard(data).rough, [0]);
});

test('還沒到的月份是 null，不會被畫成 0，也不影響合計', () => {
  const board = buildBoard(data);
  for (const line of [board.income, board.expense, board.asset, board.debt, board.net, board.worth]) {
    assert.deepEqual(line.values.slice(3), Array(9).fill(null));
    assert.ok(line.values.slice(0, 3).every((value) => typeof value === 'number'));
  }
  assert.equal(board.growth[3], null);
  assert.equal(board.saving[3], null);
});

test('收支看全年合計與占比，結餘和儲蓄率由它們算出來', () => {
  const board = buildBoard(data);
  assert.equal(board.income.total, 2000);
  assert.equal(board.dividends, 100, '收入含現金股利，畫面要寫出來');
  assert.equal(board.expense.total, 1000);
  assert.deepEqual(board.net.values.slice(0, 3), [500, -100, 600]);
  assert.equal(board.net.total, 1000);
  assert.deepEqual(board.saving.slice(0, 3), [0.5, null, 0.6], '沒有收入的月份算不出儲蓄率');
  assert.equal(board.savingYear, 0.5);
  assert.deepEqual(board.expense.children.map(({ name, total, ratio }) => [name, total, ratio]), [['餐飲', 800, 0.8], ['投資', 200, 0.2]]);
  assert.equal(board.expense.children[1].detail, '基金', '只有一個子分類時直接寫出來');
});

test('直接記在父分類的和子分類放在同一組', () => {
  const [food] = buildBoard(data).expense.children;
  assert.deepEqual(food.children.map(({ name, total }) => [name, total]), [['午餐', 600], ['餐飲', 200]]);
  assert.equal(new Set(food.children.map(({ id }) => id)).size, 2);
});

test('資產、負債與總資產看今年增減，只算到最近一個月', () => {
  const board = buildBoard(data);
  assert.equal(board.asset.total, 200);
  assert.equal(board.debt.total, -200);
  assert.deepEqual(board.worth.values.slice(0, 3), [1200, 1800, 1600], '總資產是資產減負債，不會把當月收支再算一次');
  assert.equal(board.worth.total, 400);
  assert.equal(board.growth[0], null);
  assert.equal(board.growth[1], 0.5);
});

test('百分比的寫法', () => {
  assert.equal(written(0.485), '49%');
  assert.equal(written(-0.12), '−12%');
  assert.equal(written(-0.001), '0%');
  assert.equal(written(null), '—');
});
