import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

// The generator receives only the inputs. The expected NT dollars are independent
// worked examples, checked even when recording a new reference digest.
function invoice(scenario, lines, paid, total, discount, itemAmounts, unallocatedAmount = 0) {
  const items = lines.map((line) => {
    const [subtotal, adjustedSubtotal] = Array.isArray(line) ? line : [line, line];
    return { subtotal, adjustedSubtotal };
  });
  return { input: { scenario, items, paid, total, discount }, expected: { itemAmounts, unallocatedAmount } };
}

const invoices = [
  invoice('equal-remainders', ['1', '1', '1'], 2, 3, '0', [1, 1, 0]),
  invoice('split-one', ['1', '1'], 1, 2, '0', [1, 0]),
  invoice('half-up', ['9.5'], 10, 10, '0', [10]),
  invoice('below-half', ['9.49999999999999999999'], 10, 10, '0', [0], 10),
  invoice('discount-half', [['11', '9.5']], 8, 10, '1.5', [8]),
  invoice('discount-below', [['11', '9.49']], 8, 10, '1.51', [0], 8),
  invoice('negative-weight', [['10', '-5'], '5'], 5, 15, '0', [0, 5]),
  invoice('empty-field', ['', '7'], 7, 7, '0', [0, 7]),
  invoice('no-positive-weight', [['7', '-1'], ['7', '']], 10, 14, '0', [0, 0], 10),
  invoice('no-items', [], 10, 10, '0', [], 10),
  invoice('tiny-weights', [['1', '0.00000000000000000001'], ['1', '0.00000000000000000002']], 1, 2, '0', [0, 1]),
  invoice('max-payment', ['1', '1'], Number.MAX_SAFE_INTEGER, 2, '0', [4503599627370496, 4503599627370495]),
];

export const invoiceInputs = invoices.map(({ input }) => input);

function checkCases(rows, cases) {
  for (const { input, expected } of cases) {
    const matches = rows.filter((row) => row.scenario === input.scenario);
    assert.equal(matches.length, 1, 'expected one allocation case for ' + input.scenario);
    const result = expected === null ? { error: true } : { out: expected };
    assert.deepEqual(matches[0], { ...input, ...result }, input.scenario);
  }
}

export function checkInvoiceAllocations(rows) {
  checkCases(rows, invoices);
}

// Reuse the project vectors also exercised by the web and mobile clients.
const shared = JSON.parse(readFileSync(new URL('../../shared/repayment-allocation/cases.json', import.meta.url), 'utf8'));
assert.ok(shared.length >= 10, 'missing shared repayment cases');
assert.equal(new Set(shared.map((row) => row.name)).size, shared.length, 'duplicate repayment name');

function repayment(scenario, paid, debts, amounts) {
  const cards = debts.map((debt, i) => ({ id: 'c' + i, debt }));
  const expected = amounts === null ? null : amounts.map((amount, i) => ({ cardId: 'c' + i, amount }));
  return { input: { scenario, cards, paid }, expected };
}

const max = Number.MAX_SAFE_INTEGER;
const repayments = [
  ...shared.map(({ name, totalAmount, debts, expected }) => repayment('shared-' + name, totalAmount, debts, expected)),
  // Rounding both halves up leaves one excess dollar to subtract from the first largest debt.
  repayment('max-payment', max, [1, 1], [4503599627370495, 4503599627370496]),
  repayment('near-half', 3, [max, max - 1], [2, 1]),
];
const invalidDebts = [
  repayment('zero-debt', 30, [0, 5], null),
  repayment('negative-debt', 30, [-1, 5], null),
  repayment('fractional-debt', 30, [1.5, 5], null),
];

export const repaymentInputs = repayments.map(({ input }) => input);
export const invalidDebtInputs = invalidDebts.map(({ input }) => input);

export function checkRepayments(rows) {
  checkCases(rows, [...repayments, ...invalidDebts]);
}
