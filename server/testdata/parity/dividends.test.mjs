import assert from 'node:assert/strict';
import test from 'node:test';
import { settleDividendBuys } from './dividends.mjs';

const stock = '[SYNTH] 股票股利配發 | 測試';
const drip = '[DRIP] 股利再投資 | 每股 $100';

// 每一筆買進是 [備註, 建立時間, 其他欄位]，回傳還原後的建立時間。
function settle(...buys) {
  const rows = buys.map(([note, created, more], i) => ({ id: 'b' + i, type: 'buy', note, created_at: created, linked_dividend_id: 'd', ...more }));
  settleDividendBuys(new Map([
    ['public.stock_dividends', { rows: [{ id: 'd', created_at: '1000' }, { id: 'old', created_at: null }] }],
    ['public.stock_transactions', { rows }],
  ]));
  return rows.map((row) => row.created_at);
}

test('只還原合成買進依序比股利晚的那幾毫秒', () => {
  assert.deepEqual(settle([stock, '1001'], [drip, '1002']), ['1000', '1000']);
  assert.deepEqual(settle([drip, '1002'], [stock, '1001']), ['1000', '1000']); // 和資料列的先後無關
  assert.deepEqual(settle([stock, '1001']), ['1000']);
  assert.deepEqual(settle([drip, '1001']), ['1000']);
});

test('其他時間差和一般交易都要留著，才會算成差異', () => {
  for (const buys of [
    [[stock, '1002'], [drip, '1001']], // 順序顛倒
    [[stock, '1001'], [drip, '1001']], // 沒有分開
    [[stock, '1001'], [drip, '1003']],
    [[stock, '1000'], [drip, '1001']],
    [[stock, '1002']],
    [[drip, '999']],
    [[drip, null]],
    [['一般買進', '1001']],
    [[stock, '1001'], ['一般買進', '1002']],
    [[stock, '1001', { type: 'sell' }]],
    [[stock, '1001', { linked_dividend_id: '' }]],
    [[stock, '1001', { linked_dividend_id: 'gone' }]],
    [[stock, '1001', { linked_dividend_id: 'old' }]],
  ]) assert.deepEqual(settle(...buys), buys.map(([, created]) => created));
  settleDividendBuys(new Map());
});
