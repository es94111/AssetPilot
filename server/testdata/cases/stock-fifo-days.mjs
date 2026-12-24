// 同一天有買有賣時的先進先出。Node 與 Go 共用同一份案例，沒有日期的 2,000 組在 fifo。
import assert from 'node:assert/strict';
import { int, lib, pick, rnd, save, series } from '../cases-kit.mjs';
import { fifoReference } from '../check-fifo.mjs';

const { calcFifoLots, settleSameDayBuysFirst } = await lib('moneyDecimal');
const buy = (date, shares, price, fee = 0) => ({ date, type: 'buy', shares, price, fee, tax: 0 });
const sell = (date, shares, price, fee = 0, tax = 0) => ({ date, type: 'sell', shares, price, fee, tax });
// 手算的案例：交易、已實現損益、剩餘成本。
const examples = [
  [[sell('2026-01-05', 1000, 510), buy('2026-01-05', 1000, 500)], '10000', '0'],
  [[buy('2026-01-02', 400, 480), sell('2026-01-05', 1000, 510), buy('2026-01-05', 600, 500), buy('2026-01-05', 100, 505)], '18000', '50500'],
  [[buy('2026-01-02', 1000, 480), sell('2026-01-05', 1000, 510), buy('2026-01-05', 1000, 500)], '30000', '500000'], // 持股足夠，不調整
  [[sell('2026-01-05', 1000, 510), buy('2026-01-06', 1000, 500)], '510000', '500000'], // 隔天才買，仍然沒有成本
];
for (const [txs, gain, cost] of examples) {
  const r = calcFifoLots(structuredClone(txs));
  assert.deepEqual([String(r.realizedPL), String(r.totalCost)], [gain, cost]);
}
const random = () => series(int(2, 14), () => {
  const date = '2026-01-0' + int(1, 4);
  const shares = pick([int(1, 5) * 100, int(1, 5) * 100, rnd() < 0.5 ? 0.1 : 0.3]);
  const price = Number((rnd() * 900 + 1).toFixed(2));
  return rnd() < 0.55 ? buy(date, shares, price, int(0, 400)) : sell(date, shares, price, int(0, 400), int(0, 900));
}).sort((a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : 0));
let changed = 0;
save('fifo-days', [...examples.map(([txs]) => structuredClone(txs)), ...series(3000, random)].map((txs) => {
  const order = settleSameDayBuysFirst(txs).map((t) => txs.indexOf(t));
  if (order.some((n, i) => n !== i)) changed++;
  return { ...fifoReference(calcFifoLots, txs), order };
}));
assert(changed > 500 && changed < 2800, '調整與不調整先後的案例都要有：' + changed);
