import assert from 'node:assert/strict';

// Check coverage even when recording a new digest. Only Node generates the answers.
export function checkAnnualPerformance(rows) {
  function annual(scenario, year = 2024) {
    const matches = rows.filter((row) => row.scenario === scenario);
    assert.equal(matches.length, 1, 'expected one performance case for ' + scenario);
    const [{ input, out }] = matches;
    assert.equal(input.from, year + '-01-01');
    assert.equal(input.to, year + '-12-31');
    assert.equal(out.daily.length, year === 2024 ? 366 : 365);
    const missing = out.daily.filter((day) => day.value === null);
    assert.equal(missing.length, scenario === 'quote-8-days' ? 1 : 0, scenario);
    assert.equal(out.trend.length, 13); // Opening valuation plus twelve month ends.
    assert.equal(out.trend[2].date, year === 2024 ? '2024-02-29' : '2023-02-28');
    return matches[0];
  }

  for (const [name, year, growth] of [
    ['common-year', 2023, 1.1],
    ['leap-year', 2024, 1.1],
    ['loss', 2024, 0.5],
    ['flat', 2024, 1],
  ]) {
    const { out } = annual(name, year);
    assert.equal(out.xirr.status, 'ok');
    assert.match(out.xirr.rate, /^-?\d+\.\d{8}$/);
    assert.equal(out.twr.status, 'ok');
    assert.equal(out.twr.twr, (growth - 1).toFixed(8));
    const annualRate = growth ** (365 / out.daily.length) - 1;
    assert.ok(Math.abs(Number(out.xirr.rate) - annualRate) < 1e-8, name);
  }

  for (const [name, proceeds, contribution, end] of [
    ['partial-sale', '585.00', '0.00', '600.00'],
    ['liquidation', '1185.00', '0.00', '0.00'],
    ['zero-proceeds', '0.00', '0.00', '0.00'],
    ['negative-proceeds', '0.00', '19.00', '0.00'],
  ]) {
    const { input, out } = annual(name);
    const sale = input.transactions.find((tx) => tx.type === 'sell');
    assert.ok(sale, name);
    assert.equal(out.summary.feesAndTaxes, (sale.fee + sale.tax).toFixed(2));
    assert.equal(out.summary.withdrawals, proceeds);
    assert.equal(out.summary.contributions, contribution);
    assert.equal(out.summary.endValue, end);
    assert.equal(out.daily.at(-1).value, String(Number(end)));
  }

  const carried = annual('quote-7-days');
  assert.equal(carried.input.prices.s.at(-1).date, '2024-12-24');
  assert.equal(carried.out.daily.at(-1).value, '1100');
  assert.deepEqual(carried.out.missingPrices, []);
  const expired = annual('quote-8-days');
  assert.equal(expired.input.prices.s.at(-1).date, '2024-12-23');
  assert.equal(expired.out.daily.at(-2).value, '1100');
  assert.equal(expired.out.daily.at(-1).value, null);
  assert.deepEqual(expired.out.missingPrices, [{ date: '2024-12-31', stockId: 's', symbol: '2330' }]);
  assert.equal(expired.out.twr.status, 'incomplete');
  assert.equal(expired.out.xirr.reason, 'missing-valuation');

  const converted = annual('usd-to-twd');
  const unavailable = annual('missing-fx');
  assert.equal(converted.out.fx.status, 'ok');
  assert.equal(converted.out.fx.rate, '32');
  assert.equal(converted.out.fx.summary.endValue, '35200.00');
  assert.equal(unavailable.input.fx.nativeRateToTwd, null);
  assert.equal(unavailable.out.fx.status, 'unavailable');
  assert.equal(unavailable.out.fx.rate, null);
  assert.equal(unavailable.out.fx.summary, null);
  assert.equal(unavailable.out.summary.endValue, '1100.00');
  assert.deepEqual(unavailable.out.summary, converted.out.summary);
}
