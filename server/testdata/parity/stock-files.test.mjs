import assert from 'node:assert/strict';
import test from 'node:test';
import { requestsFor, suites } from './scenarios.mjs';
import { settleImportedDividends } from './stock-files.mjs';

// times 依序是 股利 1、股票股利、再投資、股利 2、股利 3、股票股利 的建立時間。回傳還原後的時間。
function settle(times, change = () => {}) {
  const [one, stock, drip, two, three, last] = times;
  const dividends = [
    { id: 'c', note: '匯檔 3', created_at: three }, { id: 'a', note: '匯檔 1', created_at: one }, { id: 'b', note: '匯檔 2', created_at: two },
    { id: 'x', note: '其他', created_at: '1007' },
  ];
  const buys = [
    { id: '3', type: 'buy', note: '[SYNTH] 股票股利配發 匯檔 3', created_at: last, linked_dividend_id: 'c' },
    { id: '2', type: 'buy', note: '[DRIP] 股利再投資 | 每股 $75 匯檔 1', created_at: drip, linked_dividend_id: 'a' },
    { id: '1', type: 'buy', note: '[SYNTH] 股票股利配發 匯檔 1', created_at: stock, linked_dividend_id: 'a' },
    { id: '4', type: 'buy', note: '[SYNTH] 股票股利配發 其他', created_at: '1008', linked_dividend_id: 'x' },
  ];
  change(dividends, buys);
  settleImportedDividends(new Map([['public.stock_dividends', { rows: dividends }], ['public.stock_transactions', { rows: buys }]]));
  assert.deepEqual([dividends.at(-1).created_at, buys.at(-1).created_at], ['1007', '1008'], '不能動到其他股利');
  return [dividends[1], buys[2], buys[1], dividends[2], dividends[0], buys[0]].map((row) => row.created_at);
}

test('一次匯入的股利依序各晚一毫秒時還原成相同時間', () => {
  assert.deepEqual(settle(['1000', '1001', '1002', '1003', '1004', '1005']), Array(6).fill('1000'));
});

test('多差一毫秒、順序不對或沒有分開都要留著，才會算成差異', () => {
  for (const times of [
    ['1000', '1001', '1002', '1003', '1004', '1006'], // 最後一筆多晚一毫秒
    ['1000', '1001', '1002', '1004', '1005', '1006'],
    ['1000', '1002', '1001', '1003', '1004', '1005'], // 再投資排在股票股利前面
    ['1000', '1001', '1002', '1004', '1003', '1005'],
    ['1000', '1000', '1001', '1002', '1003', '1004'],
    ['1000', '1001', '1002', '1003', '1004', null],
  ]) assert.deepEqual(settle(times), times);
  // 買進少了一筆，後面就接不起來。
  const times = ['1000', '1001', '1002', '1003', '1004', '1005'];
  assert.deepEqual(settle(times, (_, buys) => { buys[1].linked_dividend_id = ''; }), times);
  settleImportedDividends(new Map());
});

test('匯入匯出的步驟接在股利之後，匯出只查自己的月份', () => {
  const requests = requestsFor(suites.get('investments'));
  const steps = requests.filter((c) => c.name.includes('/file-'));
  assert.equal(steps.length, 10);
  assert.deepEqual(requests.slice(-steps.length), steps);
  for (const c of steps.filter((c) => c.sheet)) assert.match(c.path, /&dateFrom=2025-03-01&dateTo=2025-03-31$/);
  assert.equal(new Set(steps.map((c) => c.headers['X-Ledger-Id'])).size, 1);
});
