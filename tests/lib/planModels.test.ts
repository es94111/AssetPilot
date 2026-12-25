// 預算與固定收支頁面的整理規則
import assert from 'node:assert/strict';
import test from 'node:test';

import { categoryOnly, budgetRows, fixedMonthly, type Budget, type Category } from '../../components/features/budget/model.ts';
import { convert, describe, editValues, monthly, newValues, nextWeek, suggestedValues, type Account, type Rule } from '../../components/features/recurring/model.ts';

const TODAY = '2026-12-15';
const categories = [{ id: 'food', name: '餐飲', type: 'expense', parentId: null }, { id: 'drink', name: '飲料', type: 'expense', parentId: 'food' }] as unknown as Category[];
const accounts: Account[] = [{ id: 'bank', name: '銀行', currency: 'TWD', category: 'bank' }, { id: 'card', name: '信用卡', currency: 'TWD', category: 'credit_card', overseasFeeRate: 1.5 }];
const rule = (over: Partial<Rule>): Rule => ({
  id: over.note ?? 'r', type: 'expense', amount: 100, categoryId: 'food', accountId: 'bank', frequency: 'monthly', startDate: '2026-12-20', note: 'r', isActive: true, lastGenerated: null,
  fxFee: 0, excludeFromStats: false, needsAttention: false, nextDate: over.startDate ?? '2026-12-20', currency: 'TWD', fxRate: 1, originalAmount: over.amount ?? 100, ...over,
});
const look = (...rules: Rule[]) => describe(rules, categories, accounts, TODAY, (type) => type);

test('父子都設預算時，合計只算父分類一次', () => {
  const budgets = [{ id: 'a', categoryId: 'food', amount: 3000, used: 700 }, { id: 'b', categoryId: 'drink', amount: 500, used: 700 }] as unknown as Budget[];
  const rows = budgetRows({ yearMonth: '2026-12', today: TODAY, days: 31, budgets, categories, rules: [], ahead: [] });
  assert.deepEqual(rows.map((row) => [row.name, row.inside]), [['餐飲', false], ['飲料', true]]);
  assert.deepEqual(categoryOnly(rows, budgets, categories, 16), { total: 3000, used: 700, fixedLeft: 0, left: 2300, perDay: 140 });
});

test('每月固定支出：子分類也算進父分類，停住和不計入統計的不算', () => {
  const sums = fixedMonthly([rule({ categoryId: 'drink', amount: 1200, frequency: 'yearly' }), rule({ amount: 500 }), rule({ amount: 9, excludeFromStats: true }), rule({ amount: 9, needsAttention: true })], categories);
  assert.deepEqual(['', 'food', 'drink'].map((id) => Math.round(sums.get(id) ?? 0)), [600, 600, 100]);
});

test('固定收支分組：停住、沒補記、7 天內、之後、暫停', () => {
  const items = look(
    rule({ note: '之後', startDate: '2026-12-23' }), rule({ note: '7 天內', startDate: '2026-12-22' }), rule({ note: '暫停', isActive: false }),
    rule({ note: '沒補記', startDate: '2026-11-10' }), rule({ note: '停住', startDate: '2026-10-31', needsAttention: true, categoryId: 'gone' }),
  );
  assert.deepEqual(items.map((item) => [item.name, item.group, item.missed.length]), [['停住', 'stopped', 2], ['沒補記', 'missed', 2], ['暫停', 'paused', 0], ['7 天內', 'soon', 0], ['之後', 'later', 0]]);
});

test('同一天的順序：收入在前、支出在後，同類照金額大到小', () => {
  const on = (note: string, type: string, amount: number, startDate = '2027-01-05') => rule({ note, type, amount, startDate });
  const items = look(on('健身房', 'expense', 1200), on('房租', 'expense', 18000), on('明天', 'expense', 5, '2026-12-16'), on('獎金', 'income', 500), on('薪水', 'income', 68500));
  assert.deepEqual(items.map((item) => item.name), ['明天', '薪水', '獎金', '房租', '健身房']);
});

test('停住的原因分得清楚，沒有指定的不算刪掉', () => {
  const why = (over: Partial<Rule>, places = accounts) => describe([rule({ needsAttention: true, ...over })], categories, places, TODAY, String)[0].problem;
  assert.equal(why({ categoryId: 'gone' }), 'category');
  assert.equal(why({ categoryId: null, accountId: 'gone' }), 'account');
  assert.equal(why({ accountId: 'card' }, [{ ...accounts[1], isActive: false }]), 'card');
  assert.equal(why({ categoryId: null, accountId: null }), 'unknown');
});

test('每月合計換算週期、含手續費；接下來 7 天每天的算好幾筆', () => {
  const items = look(rule({ amount: 1000, fxFee: 20 }), rule({ amount: 1200, frequency: 'yearly', startDate: '2027-03-01' }), rule({ type: 'income', amount: 50000, startDate: '2027-01-05' }), rule({ amount: 5, excludeFromStats: true, frequency: 'daily', startDate: '2026-12-16' }), rule({ amount: 9, isActive: false }));
  assert.deepEqual(monthly(items), { expense: 1120, income: 50000, excluded: 1 });
  assert.deepEqual(nextWeek(items, TODAY, '2026-12-22'), { count: 8, expense: 1055, income: 0 });
});

test('編輯外幣：換回原幣金額；手續費和自動算的不同才當成自己填的', () => {
  const foreign = rule({ amount: 3200, originalAmount: 100, currency: 'USD', fxRate: 32, accountId: 'card', fxFee: 48 });
  const auto = editValues(foreign, accounts[1]), own = editValues({ ...foreign, fxFee: 60 }, accounts[1]), none = editValues({ ...foreign, fxFee: 0 }, accounts[1]);
  assert.deepEqual([auto.amount, auto.rate, auto.feeEdited], ['100', '32', false]);
  assert.deepEqual([own.fee, own.feeEdited, none.fee, none.feeEdited], ['60', true, '0', true]);
  assert.deepEqual(convert({ type: 'expense', currency: 'USD', rate: '32' }, 100, accounts[1]), { foreign: true, feeRate: 1.5, twd: 3200, fee: 48 });
  assert.equal(convert({ type: 'income', currency: 'USD', rate: '32' }, 100, accounts[1]).fee, 0);
  const cents = rule({ amount: 310, originalAmount: 9.99, currency: 'USD', fxRate: 31 }); // 用 310 換回來會變成 10
  assert.equal(editValues(cents, accounts[0]).amount, '9.99');
  assert.deepEqual(look(cents).map((item) => [item.amount, item.original]), [[310, 9.99]]);
});

test('新增的預設：帳戶照常用幣別，建議帶原幣金額', () => {
  assert.deepEqual([newValues(TODAY, [...accounts, { id: 'usd', name: '美元', currency: 'USD' }], 'USD')].map((now) => [now.accountId, now.currency, now.startDate]), [['usd', 'USD', TODAY]]);
  const from = suggestedValues({ signature: 's', type: 'expense', amount: 320, suggestedAmount: 9.9, currency: 'usd', fxRate: '32', frequency: 'monthly', occurrences: 3, lastDate: TODAY, confidence: 1 }, TODAY);
  assert.deepEqual([from.amount, from.currency, from.rate, from.startDate], ['9.90', 'USD', '32', TODAY]);
});
