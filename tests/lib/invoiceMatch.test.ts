import assert from 'node:assert/strict';
import { test } from 'node:test';
import { findMatches, groupByPeriod, matchesSearch, nextAfter, periodOf, periodStart, recentPeriods, shiftDate, standsOut, type Expense } from '../../components/features/invoices/model';

const invoice = { issueDate: '2026-12-24', invoiceTotal: 185, sellerName: '全聯實業股份有限公司' };
const spent = (patch: Partial<Expense>): Expense => ({ id: 'x', date: '2026-12-24', amount: 185, type: 'expense', ...patch });

test('發票期別', () => {
  assert.equal(periodOf('2026-11-01'), '11512');
  assert.equal(periodOf('2026-12-31'), '11512');
  assert.equal(periodStart('11512'), '2026-11-01');
  assert.deepEqual(recentPeriods('2026-01-05', 3), ['11502', '11412', '11410']);
  assert.equal(shiftDate('2026-01-01', -1), '2025-12-31');
  assert.deepEqual(groupByPeriod([{ issueDate: '2026-12-01' }, { issueDate: '2026-11-30' }, { issueDate: '2026-10-31' }]).map((group) => [group.period, group.invoices.length]), [['11512', 2], ['11510', 1]]);
});

test('最像的候選排前面，並說得出理由', () => {
  const found = findMatches(invoice, [spent({ id: 'late', date: '2026-12-26' }), spent({ id: 'near', amount: 180 }), spent({ id: 'same' }), spent({ id: 'shop', note: '全聯' })]);
  assert.deepEqual(found.map(({ expense, tier, days, off, sameShop }) => [expense.id, tier, days, off, sameShop]), [
    ['shop', 'exact', 0, 0, true], ['same', 'exact', 0, 0, false], ['late', 'days', 2, 0, false], ['near', 'amount', 0, -5, false]]);
  assert.equal(standsOut(found), true);
});

test('兩筆一樣像時不替人決定', () => {
  assert.equal(standsOut(findMatches(invoice, [spent({ id: 'a' }), spent({ id: 'b' })])), false);
  assert.equal(standsOut([]), false);
});

test('不能綁的支出不會列出來', () => {
  const no = [spent({ type: 'income' }), spent({ currency: 'USD' }), spent({ isFxFee: true }), spent({ linkedInvoice: { id: '1' } }), spent({ amount: 185.5 }), spent({ date: '2027-01-15' }), spent({ date: '2026-12-10' }), spent({ amount: 400 })];
  assert.deepEqual(findMatches(invoice, no), []);
});

test('搜尋店名、號碼與金額', () => {
  const one = { ...invoice, invoiceNumber: 'AB12345678', invoiceTotal: 1280 } as never;
  for (const query of ['全聯', 'ab-1234', '1,280', '全聯 1280', ' ']) assert.equal(matchesSearch(one, query), true, query);
  assert.equal(matchesSearch(one, '全聯 999'), false);
});

test('處理完一張接著看下一張', () => {
  assert.equal(nextAfter(['a', 'b', 'c'], 'b'), 'c');
  assert.equal(nextAfter(['a', 'b', 'c'], 'c'), 'a');
  assert.equal(nextAfter(['a'], 'a'), null);
});
