import assert from 'node:assert/strict';

// Check the decimal helper directly. A route can impose stricter amount and
// rate constraints. Only the first four fields are passed to the generator.
const examples = [
  ['zero', 0, '32.25', 0, 0],
  ['fee-only', 0, '32.25', 7, 7],
  ['missing-rate', 12.5, null, 0, 13],
  ['zero-rate', 12.5, '0', 2, 2],
  ['empty-rate', 12.5, '', 2, 'invalid'],
  ['decimal-tie', 0.29, '50', 0, 15],
  ['negative-tie', -0.29, '50', 0, -15],
  ['fee-crosses-zero', -0.5, '1', 1, 1],
  ['below-half', 1, '0.49999999999999999999', 0, 0],
  ['above-half', 1, '0.50000000000000000001', 0, 1],
  ['small-rate', 50000000, '0.00000001', 0, 1],
  ['large', 99999999.99, '31.25', 2, 3125000002],
  ['fx-expense', 12.34, '32.125', 3, 399],
  ['tiny-amount', 0.01, '49.99999999', 0, 0],
];

export function twdCases(compute) {
  return examples.map(([scenario, a, r, f]) => {
    try {
      return { scenario, a, r, f, out: compute(a, r, f) };
    } catch (err) {
      if (r !== '' || !err.message.startsWith('[DecimalError] Invalid argument')) throw err;
      return { scenario, a, r, f, invalidRate: true };
    }
  });
}

export function checkTWD(rows) {
  for (const [scenario, a, r, f, expected] of examples) {
    const matches = rows.filter((row) => row.scenario === scenario);
    assert.equal(matches.length, 1, 'expected one TWD case ' + scenario);
    const result = expected === 'invalid' ? { invalidRate: true } : { out: expected };
    assert.deepEqual(matches[0], { scenario, a, r, f, ...result }, scenario);
  }
}
