import assert from 'node:assert/strict';
import test from 'node:test';
import { formatMoney, formatPercent, formatPrice, formatShort, moneyParts, type MoneyOptions } from '@/lib/money';
import { formatTiny } from '@/components/charts/format';
import cases from '@/shared/design/money-cases.json';

for (const [value, options, expected] of cases.formatMoney as [number, MoneyOptions, string][]) {
  test(`formatMoney(${value}, ${JSON.stringify(options)}) = ${expected}`, () => {
    assert.equal(formatMoney(value, options), expected);
    assert.equal(formatMoney(String(value), options), expected);
  });
}

for (const [value, options, expected] of cases.formatTiny as [number, MoneyOptions, string][]) {
  test(`formatTiny(${value}, ${JSON.stringify(options)}) = ${expected}`, () => assert.equal(formatTiny(value, options.currency), expected));
}

for (const [name, format] of Object.entries({ formatShort, formatPrice, formatPercent })) {
  for (const [value, expected] of cases[name as 'formatShort'] as [number, string][]) {
    test(`${name}(${value}) = ${expected}`, () => assert.equal(format(value), expected));
  }
}

test('壞掉的數字寫成 0，不會出現 NaN', () => {
  assert.equal(formatMoney('abc'), '0');
  assert.equal(formatShort(Number.NaN), '0');
  assert.equal(formatPercent(Infinity), '0.00%');
});

test('拆開的幣別保留空格，合起來和完整寫法相同', () => {
  assert.deepEqual(moneyParts(-12.5, { currency: 'eur' }), { sign: '−', currency: 'EUR ', digits: '12.50' });
  assert.deepEqual(moneyParts(-1859344, { currency: 'USD' }, 'short'), { sign: '−', currency: 'US$', digits: '185.9 萬' });
});

test('四捨五入會跨過單位時換成下一個單位', () => {
  assert.equal(formatShort(9999.6), '1 萬');
  assert.equal(formatShort(99_999_500), '1 億');
});
