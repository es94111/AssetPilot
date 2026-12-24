import assert from 'node:assert/strict';
import test from 'node:test';

import { budgetProgress, budgetTotals } from '../../lib/budgetTotals';
import { sharePrice, stockGain, stockMoney } from '../../lib/stockMoney';

test('總預算已經包含各分類，不能再加一次', () => {
  const rows = [{ amount: 45000, used: 35237 }, { amount: 12000, used: 9194, category_id: 'food' }, { amount: '20000', used: '19449', categoryId: 'home' }];
  assert.deepEqual(budgetTotals(rows), { amount: 45000, used: 35237 });
  assert.deepEqual(budgetTotals(rows.slice(1)), { amount: 32000, used: 28643 }); // 沒有總預算才相加
  assert.deepEqual(budgetTotals([]), { amount: 0, used: 0 });
});

test('父分類的已使用包含子分類，兩個都設預算時只算父分類', () => {
  const categories = [{ id: 'food', parentId: '' }, { id: 'lunch', parentId: 'food' }, { id: 'home', parentId: null }, { id: 'rent', parentId: 'home' }];
  const food = { amount: 12000, used: 9194, categoryId: 'food' };
  const lunch = { amount: 5000, used: 4100, category_id: 'lunch' };
  const rent = { amount: 18000, used: 18000, categoryId: 'rent' };
  assert.deepEqual(budgetTotals([food, lunch, rent], categories), { amount: 30000, used: 27194 });
  assert.deepEqual(budgetTotals([lunch, rent], categories), { amount: 23000, used: 22100 }); // 父分類沒設預算，子分類照算
});

test('預算超出時寫出真正的百分比，長條最多畫滿', () => {
  assert.deepEqual(budgetProgress(8400, 6000), { percent: 140, bar: 100, status: 'over' });
  assert.deepEqual(budgetProgress(6000, 6000), { percent: 100, bar: 100, status: 'near' }); // 剛好用完不算超出
  assert.deepEqual(budgetProgress(6010, 6000), { percent: 101, bar: 100, status: 'over' }); // 超出就不能寫 100%
  for (let percent = 101; percent <= 300; percent++) assert.equal(budgetProgress(percent * 100, 10000).percent, percent); // 浮點數誤差不能多出 1%
  assert.deepEqual(budgetProgress(4800, 6000), { percent: 80, bar: 80, status: 'near' });
  assert.deepEqual(budgetProgress('4790', '6000'), { percent: 80, bar: 80, status: 'ok' });
  assert.deepEqual(budgetProgress(50, 0), { percent: 101, bar: 100, status: 'over' });
  assert.deepEqual(budgetProgress(0, 6000), { percent: 0, bar: 0, status: 'ok' });
});

test('台股的股價與均價保留小數，金額取整數', () => {
  assert.equal(sharePrice(68.4, 'TWD', 'zh-TW'), 'NT$ 68.40');
  assert.equal(sharePrice('22.85', 'TWD', 'zh-TW'), 'NT$ 22.85');
  assert.equal(sharePrice(1465, 'TWD', 'zh-TW'), 'NT$ 1,465');
  assert.equal(sharePrice(1112.9999, 'TWD', 'zh-TW'), 'NT$ 1,113');
  assert.equal(sharePrice(271.3, 'usd', 'zh-TW'), '$ 271.30');
  assert.equal(stockMoney(184680.4, 'TWD', 'zh-TW'), 'NT$ 184,680');
  assert.equal(stockMoney(null, undefined, 'zh-TW'), 'NT$ 0');
});

test('負號一律在貨幣符號前面', () => {
  assert.equal(stockMoney(-4068, 'TWD', 'zh-TW'), '-NT$ 4,068');
  assert.equal(stockGain(-6889, 'TWD', 'zh-TW'), '-NT$ 6,889');
  assert.equal(stockGain(784.08, 'USD', 'zh-TW'), '+$ 784.08');
  assert.equal(stockGain(0, 'TWD', 'zh-TW'), 'NT$ 0');
  assert.equal(stockMoney(-0.3, 'TWD', 'zh-TW'), 'NT$ 0'); // 不寫 -0
});
