// 只有股利紀錄、沒有買進的配股。Node 與 Go 共用同一份案例。
import assert from 'node:assert/strict';
import { int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const { unbookedStockDividendBuys } = await lib('moneyDecimal');
const trade = (date, shares, more = {}) => ({ date, type: 'buy', shares, price: 0, note: '', linked_dividend_id: '', ...more });
const SYNTH = '[SYNTH] 股票股利配發 | x';
const dividend = (id, date, shares) => ({ id, date, stock_dividend_shares: shares });
// 手算的案例：交易、股利、還沒有買進的「日期 股數」。
const examples = [
  [[], [dividend('a', '2025-08-01', 100)], '2025-08-01 100'],
  [[trade('2025-08-01', 100, { linked_dividend_id: 'a', note: SYNTH })], [dividend('a', '2025-08-01', 100)], ''],
  [[trade('2025-08-01', 100, { note: '備註被改過' })], [dividend('a', '2025-08-01', 100)], ''], // 舊版配股
  [[trade('2025-08-02', 100, { note: SYNTH })], [dividend('a', '2025-08-01', 100)], ''], // 日期被改過，仍然只算一次
  [[trade('2025-08-02', 100, { note: '尾牙抽中' })], [dividend('a', '2025-08-01', 100)], '2025-08-01 100'], // 贈股不是配股
  [[trade('2025-08-01', 100, { price: 50, note: SYNTH })], [dividend('a', '2025-08-01', 100)], '2025-08-01 100'],
  [[trade('2025-08-01', 100, { linked_dividend_id: 'b', note: SYNTH })], [dividend('a', '2025-08-01', 100), dividend('b', '2025-08-01', 100)], '2025-08-01 100'],
  [[trade('2024-08-01', 30, { note: SYNTH })], [dividend('b', '2025-08-01', 100), dividend('a', '2024-07-01', 20)], '2025-08-01 90'],
  [[trade('2025-08-01', 61.7, { linked_dividend_id: 'a', note: SYNTH })], [dividend('a', '2025-08-01', 61.7004)], ''],
];
for (const [txs, dividends, want] of examples) {
  assert.equal(unbookedStockDividendBuys(txs, dividends).map((t) => t.date + ' ' + t.shares).join(', '), want);
}
const day = () => '2025-0' + int(1, 5) + '-01';
const random = () => {
  const dividends = series(int(0, 4), (i) => dividend(pick(['a', 'b', 'c', 'd']) + i, day(), pick([10, 10, 20, 0.3, 61.7, 1.0004, 0, null])));
  const txs = series(int(0, 6), () => trade(day(), pick([10, 10, 20, 0.1, 61.7, 1, 30]), {
    type: pick(['buy', 'buy', 'buy', 'sell', 'split']), price: pick([0, 0, 0, 12.5]), note: pick([SYNTH, '股票股利配發', '抽中', '', null]),
    linked_dividend_id: pick(['', '', null, 'gone', ...dividends.map((d) => d.id)]),
  }));
  return [txs, dividends];
};
save('stock-unbooked', [...examples.map(([txs, dividends]) => [txs, dividends]), ...series(4000, random)].map(([txs, dividends]) => ({
  txs, dividends, out: unbookedStockDividendBuys(txs, dividends).map((t) => ({ id: t.linked_dividend_id, date: t.date, shares: t.shares })),
})));
