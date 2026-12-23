import assert from 'node:assert/strict';

// Distinct synthetic minima and rates reveal a swapped setting. The examples
// describe the current Node functions, including their interpretation of dates.
const custom = {
  feeRate: 0.002, feeDiscount: 0.5, feeMinLot: 9, feeMinOdd: 2,
  sellTaxRateStock: 0.004, sellTaxRateEtf: 0.002, sellTaxRateWarrant: 0.001, sellTaxMin: 3,
};

function trade(scenario, changes, fee, tax) {
  const { settings, ...fields } = changes;
  const input = {
    scenario, shares: '1000', price: '100', type: 'stock', market: 'TW',
    dayTrade: true, date: '2026-12-22', ...fields, settings: { ...custom, ...settings },
  };
  return { input, expected: { fee, tax } };
}

const examples = [
  trade('before-start', { date: '2017-04-27' }, 100, 400),
  trade('first-day', { date: '2017-04-28' }, 100, 150),
  trade('last-day', { date: '2027-12-31' }, 100, 150),
  trade('past-end', { date: '2028-01-01' }, 100, 400),
  trade('leap-day', { date: '2024-02-29' }, 100, 150),
  trade('invalid-leap-day', { date: '2025-02-29' }, 100, 400),
  trade('missing-date', { date: '' }, 100, 400),
  trade('ordinary-sale', { dayTrade: false }, 100, 400),
  trade('etf', { type: 'etf' }, 100, 200),
  trade('warrant', { type: 'warrant' }, 100, 100),
  trade('us', { market: 'US' }, 0, 0),
  trade('odd-minimum', { shares: '999', price: '0.5' }, 2, 3),
  trade('lot-minimum', { shares: '1000', price: '0.5' }, 9, 3),
  // Keep the original strings on opposite sides of the integer floor.
  trade('tax-below', { shares: '1', price: '666.6666666666666', settings: { sellTaxMin: 0 } }, 2, 0),
  trade('tax-above', { shares: '1', price: '666.6666666666667', settings: { sellTaxMin: 0 } }, 2, 1),
  trade('fee-below', { shares: '1', price: '2999.9999999999999' }, 2, 4),
  trade('fee-exact', { shares: '1', price: '3000' }, 3, 4),
  trade('empty-price', { price: '' }, 0, 0),
  trade('negative-price', { shares: '1', price: '-1' }, 0, 0),
  trade('tiny-positive', { shares: '0.000001', price: '0.000001' }, 2, 3),
];

export const tradeInputs = examples.map(({ input }) => input);

export function checkFeesAndTax(rows) {
  for (const { input, expected } of examples) {
    const matches = rows.filter((row) => row.scenario === input.scenario);
    assert.equal(matches.length, 1, 'expected one trade case for ' + input.scenario);
    assert.deepEqual(matches[0], { ...input, out: expected }, input.scenario);
  }
}
