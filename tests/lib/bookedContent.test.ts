// tests/lib/bookedContent.test.ts — 帳上的內容和要送出的內容是不是同一筆
import assert from 'node:assert/strict';
import test from 'node:test';
import { bookedId, contentOf, justInserted, matchesBooked } from '../../lib/bookedContent.ts';

const row = { id: 'a', type: 'expense', date: '2026-12-01', amount: 320, originalAmount: 10, currency: 'USD', fxRate: '32.000000', categoryId: 'c', accountId: null, note: '', excludeFromStats: 0, tags: [{ id: 't2' }, { id: 't1' }], fxFee: 5 };
const body = { type: 'expense', date: '2026-12-01', amount: 10, currency: 'USD', fxRate: 32, categoryId: 'c', accountId: null, note: '', excludeFromStats: false, tagIds: ['t1', 't2'], fxFee: 5 };

test('外幣比原幣金額，標籤不管順序，空白和 null 相同', () => {
  assert.equal(matchesBooked(row, body), true);
  assert.equal(matchesBooked({ ...row, note: null, accountId: undefined }, body), true);
  assert.equal(matchesBooked(row, contentOf(row)), true);
});

test('任何一欄不同都不算同一筆', () => {
  for (const change of [{ type: 'income' }, { date: '2026-12-02' }, { amount: 10.01 }, { currency: 'JPY' }, { fxRate: 31 }, { categoryId: 'd' }, { accountId: 'x' }, { note: '咖啡' }, { excludeFromStats: true }, { tagIds: ['t1'] }, { fxFee: 6 }]) {
    assert.equal(matchesBooked(row, { ...body, ...change }), false, JSON.stringify(change));
  }
  assert.equal(matchesBooked(row, { ...body, fxFee: null }), true, '手續費由伺服器算，沒有可以比的數字');
});

test('轉帳比兩邊的帳戶，沒寫備註時伺服器會寫成「轉帳」', () => {
  const out = { type: 'transfer_out', date: '2026-12-01', amount: 50, accountId: 'a', toAccountId: 'b', note: '轉帳' };
  const send = { date: '2026-12-01', amount: 50, fromAccountId: 'a', toAccountId: 'b', note: '' };
  assert.equal(matchesBooked(out, send), true);
  assert.equal(matchesBooked(out, { ...send, toAccountId: 'c' }), false);
  assert.equal(matchesBooked(out, { ...send, note: '房租' }), false);
  assert.equal(matchesBooked(out, { ...body, amount: 50 }), false, '帳上是轉帳，要記的是支出');
});

test('從回應看得出有沒有記好、是不是剛剛才記的', () => {
  assert.equal(bookedId({ id: 'x' }), 'x');
  assert.equal(bookedId({ transferOut: { id: 'y' } }), 'y');
  for (const reply of [null, undefined, {}]) assert.equal(bookedId(reply), '');
  assert.equal(justInserted({ id: 'x', inserted: true }, body), true);
  assert.equal(justInserted({ id: 'x', inserted: false }, body), false);
  const send = { date: '2026-12-01', amount: 50, fromAccountId: 'a', toAccountId: 'b' };
  const out = { id: 'y', date: '2026-12-01', amount: 50, accountId: 'a', toAccountId: 'b' };
  assert.equal(justInserted({ transferOut: out }, send), true);
  assert.equal(justInserted({ transferOut: { ...out, amount: 60 } }, send), false);
});
