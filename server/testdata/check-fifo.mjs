import assert from 'node:assert/strict';

const buy = (shares, price, fee = 0) => ({ type: 'buy', shares, price, fee, tax: 0 });
const sell = (shares, price, fee = 0, tax = 0) => ({ type: 'sell', shares, price, fee, tax });

// The generator only receives inputs. Check these totals independently before
// accepting a new digest. The last three columns are shares, cost and gain.
const examples = [
  ['empty', [], '0', '0', '0'],
  ['open-lots', [buy(1, 100, 1), buy(2, 30, 0.5)], '3', '161.5', '0'],
  ['close', [buy(100, 10, 2), sell(100, 12, 3, 4)], '0', '0', '191'],
  ['offset', [buy(4, 10, 2), sell(2, 15, 1, 1), buy(6, 20, 6), sell(5, 16, 2, 1)], '3', '63', '0'],
  ['exact-lot', [buy(1, 10, 1), buy(2, 8, 2), sell(1, 10)], '2', '18', '-1'],
  ['partial-lot', [buy(2, 10, 1), buy(4, 20, 2), buy(3, 1, 3), sell(3, 20, 1, 0.5)], '6', '67.5', '17'],
  ['fractional', [buy(0.3, 10, 0.03), sell(0.1, 11, 0.01, 0.01)], '0.2', '2.02', '0.07'],
  ['tiny', [buy(0.000001, 1000000, 0.01), sell(0.000001, 1010000)], '0', '0', '0'],
  ['stock-dividend', [buy(2, 0), sell(1, 50, 1, 1)], '1', '0', '48'],
  ['reinvestment', [buy(1, 10, 0.2), buy(0.5, 20, 0.1), sell(1.25, 14, 0.1, 0.02)], '0.25', '5.05', '2.13'],
  ['reopen', [buy(1, 1), sell(1, 2), buy(2, 3, 1)], '2', '7', '1'],
  ['identical-sales', [buy(3, 0.1), sell(1, 0.3), sell(1, 0.3)], '1', '0.1', '0.4'],
  ['negative-net', [buy(2, 0.5), sell(2, 0.1, 1, 1)], '0', '0', '-2.8'],
  ['large', [buy(1000000, 1000000, 0.01), sell(999999, 1000000)], '1', '1000000.00000001', '-0.00999999'],
  // decimal.js retains 20 significant digits at each step, including the last fee split.
  ['third-left', [buy(3, 10, 1), sell(1, 10), sell(1, 10)], '1', '10.333333333333333333', '-0.666666666666666666'],
  ['third-close', [buy(3, 10, 1), sell(1, 10), sell(1, 10), sell(1, 10)], '0', '0', '-0.999999999999999999'],
];

export const fifoInputs = examples.map(([scenario, txs]) => ({ scenario, txs: structuredClone(txs) }));

export function fifoReference(calculate, txs) {
  const r = calculate(txs);
  return {
    txs,
    totalShares: String(r.totalShares),
    totalCost: String(r.totalCost),
    realizedPL: String(r.realizedPL),
    lots: r.lots.map((l) => ({ shares: String(l.shares), price: String(l.price), fee: String(l.fee) })),
    sells: r.sellEntries.map((e) => ({
      tradeIndex: txs.indexOf(e.tx),
      sellRevenue: String(e.sellRevenue),
      totalCost: String(e.totalCost),
      realizedPL: String(e.realizedPL),
      costPerShare: String(e.costPerShare),
      returnRate: String(e.returnRate),
    })),
  };
}

export function checkFIFO(rows) {
  for (const row of rows) {
    assert.ok(Array.isArray(row.lots), 'FIFO open lots missing');
    assert.deepEqual(row.sells.map((s) => s.tradeIndex),
      row.txs.flatMap((tx, i) => tx.type === 'sell' ? [i] : []), 'FIFO sale order');
    for (const sale of row.sells) {
      for (const field of ['sellRevenue', 'totalCost', 'realizedPL', 'costPerShare', 'returnRate']) {
        assert.equal(typeof sale[field], 'string', 'missing FIFO sale ' + field);
      }
    }
  }
  for (const [scenario, txs, shares, cost, gain] of examples) {
    const matches = rows.filter((r) => r.scenario === scenario);
    assert.equal(matches.length, 1, 'expected one FIFO case ' + scenario);
    const [r] = matches;
    assert.deepEqual(r.txs, txs, scenario);
    assert.deepEqual([r.totalShares, r.totalCost, r.realizedPL], [shares, cost, gain], scenario);
    if (scenario === 'offset') {
      assert.deepEqual(r.sells.map((s) => [s.sellRevenue, s.totalCost, s.realizedPL]),
        [['28', '21', '7'], ['77', '84', '-7']]);
    }
    if (scenario === 'stock-dividend') assert.equal(r.sells[0].returnRate, '0');
    if (scenario === 'partial-lot') {
      assert.deepEqual(r.lots, [{ shares: '3', price: '20', fee: '1.5' }, { shares: '3', price: '1', fee: '3' }]);
    }
    if (scenario === 'third-left') assert.equal(r.lots[0].fee, '0.33333333333333333333');
  }
}
