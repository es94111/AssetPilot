import assert from 'node:assert/strict';
import test from 'node:test';

import { budgetTotals } from '../../lib/budgetTotals';
import { sharePrice, stockGain, stockMoney } from '../../lib/stockMoney';

test('總預算已經包含各分類，不能再加一次', () => {
  const rows = [{ amount: 45000, used: 35237 }, { amount: 12000, used: 9194, category_id: 'food' }, { amount: '20000', used: '19449', categoryId: 'home' }];
  assert.deepEqual(budgetTotals(rows), { amount: 45000, used: 35237 });
  assert.deepEqual(budgetTotals(rows.slice(1)), { amount: 32000, used: 28643 }); // 沒有總預算才相加
  assert.deepEqual(budgetTotals([]), { amount: 0, used: 0 });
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
