import assert from 'node:assert/strict';
import test from 'node:test';
import {
  cashElsewhere, closingOf, groupAccounts, hasNoRate, lastBillLeft, sortAccounts, type Account,
} from '../../components/features/accounts/model.ts';
import {
  createRefs, decimalsOf, methodFor, overpaid, payersFor, previewShares, repayTargets, sameDebts, targetId, type PayableCard,
} from '../../components/features/accounts/repay/repayPlan.ts';

import { problemOf, valuesOf } from '../../components/features/accounts/form/accountForm.ts';
import { kindOf } from '../../components/features/accounts/model.ts';
import cases from '@/shared/design/account-kind-cases.json';

const account = (id: string, more: Partial<Account> = {}): Account => ({
  id, name: id, category: 'bank', currency: 'TWD', balance: 0, twdAccumulated: more.balance ?? 0, initialBalance: 0, excludeFromTotal: false, isActive: true,
  linkedBankId: null, overseasFeeRate: null, statementClosingDay: null, cycleStart: null, cycleEnd: null, cycleSpending: null,
  lastCycleStart: null, lastCycleEnd: null, lastCycleSpending: null, lastCyclePayment: null, created_at: '2026-01-01', updatedAt: 1, ...more,
});
const card = (id: string, balance: number, more: Partial<Account> = {}) => account(id, { category: 'credit_card', balance, linkedBankId: 'bank', ...more });
const payable = (id: string, debt: number, more: Partial<PayableCard> = {}): PayableCard => ({ id, name: id, currency: 'TWD', debt, debtInCardCurrency: debt, ...more });
const plain = { sort: 'manual', ids: [] } as const;

test('分組的順序固定，停用的卡片在最後，沒有帳戶的組不出現', () => {
  const groups = groupAccounts([card('old', 0, { isActive: false }), account('broker', { category: 'securities' }), card('visa', -10), account('cash', { category: 'cash' }), account('odd', { category: 'legacy' })], { ...plain, ids: [] }, []);
  assert.deepEqual(groups.map(({ id }) => id), ['cash', 'cards', 'securities', 'other', 'inactive']);
});

test('帳戶種類的分組、圖示與顏色和 App 相同', () => {
  for (const { category, group, icon, tone } of cases.kinds) assert.deepEqual([kindOf(category).group, kindOf(category).icon, kindOf(category).tone], [group, icon, tone], category);
});

for (const { name, arranged, accounts, expected } of cases.order) {
  test(`帳戶的順序和 App 相同：${name}`, () => {
    const list = accounts.map(({ id, createdAt, ...rest }) => account(id, { ...rest, created_at: createdAt }));
    assert.deepEqual(groupAccounts(list, { sort: 'manual', ids: arranged }, []).flatMap((group) => group.accounts.map(({ id }) => id)), expected);
  });
}

test('小計只算計入總資產又有匯率的，信用卡只加欠款', () => {
  const groups = groupAccounts([
    account('a', { balance: 1000 }), account('hidden', { balance: 500, excludeFromTotal: true }), account('thb', { currency: 'THB', balance: 300, twdAccumulated: 300 }),
    account('usd', { currency: 'USD', balance: 10, twdAccumulated: 314.2 }), card('owe', -200), card('extra', 50),
  ], { ...plain, ids: [] }, []);
  assert.deepEqual(groups.map(({ id, total }) => [id, total]), [['cash', 1314.2], ['cards', -200]]);
});

test('證券、其他與多繳的錢另外列，和首頁的「現金與銀行」加得起來', () => {
  const accounts = [account('a', { balance: 1000 }), account('broker', { category: 'securities', balance: 300 }), card('extra', 50), card('owe', -200), account('odd', { category: 'legacy', balance: 7 })];
  assert.deepEqual(cashElsewhere(accounts, []), { securities: 300, other: 7, prepaid: 50 });
});

test('沒有匯率的外幣看得出來：設過的匯率剛好是 1 不算', () => {
  const thb = account('thb', { currency: 'THB', balance: 300, twdAccumulated: 300 });
  assert.equal(hasNoRate(thb, []), true);
  assert.equal(hasNoRate(thb, [{ currency: 'THB', rateToTwd: 1 }]), false);
  assert.equal(hasNoRate({ ...thb, balance: 0, twdAccumulated: 0 }, []), false);
  assert.equal(hasNoRate(account('usd', { currency: 'USD', balance: 10, twdAccumulated: 314.2 }), []), false);
});

test('排序：自己排的在前面，其他照加入先後；信用卡欠得多的在前面', () => {
  const list = [account('c', { created_at: '2026-01-03', balance: 5 }), account('a', { balance: 9 }), account('b', { balance: 1 })];
  const ids = (sort: 'manual' | 'balance' | 'name', order: string[] = []) => sortAccounts(list, { sort, ids: order }).map(({ id }) => id);
  assert.deepEqual(ids('manual'), ['a', 'b', 'c']);
  assert.deepEqual(ids('manual', ['c', 'gone']), ['c', 'a', 'b']);
  assert.deepEqual(ids('balance'), ['a', 'c', 'b']);
  assert.deepEqual(sortAccounts([card('small', -1), card('big', -9), card('extra', 3)], { sort: 'balance', ids: [] }).map(({ id }) => id), ['big', 'small', 'extra']);
});

test('結帳日還有幾天，跨年也對；上一期帳單還差多少不會是負的', () => {
  assert.deepEqual(closingOf({ cycleEnd: '2027-01-12' }, '2026-12-24'), { date: '2027-01-12', days: 19 });
  assert.equal(closingOf({ cycleEnd: '2026-12-24' }, '2026-12-24')?.days, 0);
  assert.equal(closingOf({ cycleEnd: null }, '2026-12-24'), null);
  assert.equal(lastBillLeft({ lastCycleSpending: 9215.1, lastCyclePayment: 9000 }), 215.1);
  assert.equal(lastBillLeft({ lastCycleSpending: 100, lastCyclePayment: 300 }), 0);
  assert.equal(lastBillLeft({ lastCycleSpending: null, lastCyclePayment: null }), null);
});

test('可以還的：同一個帳戶扣兩張以上才有「一起還」，沒有欠款的卡不列', () => {
  const accounts = [account('bank'), card('one', -10), card('two', -20), card('paid', 0), card('free', -5, { linkedBankId: null })];
  assert.deepEqual(repayTargets(accounts).map(targetId), ['bank:bank', 'one', 'two', 'free']);
  assert.deepEqual(repayTargets([account('bank'), card('one', -10)]).map(targetId), ['one']);
});

test('還款的方法：只挑一張用轉帳，唯一的一張和一起還用信用卡還款，幣別不同又不是唯一時不能還', () => {
  const bank = account('bank'), cash = account('wallet', { category: 'cash' }), usd = account('usd', { currency: 'USD' });
  const one = card('one', -10), two = card('two', -20), dollar = card('dollar', -3.5, { currency: 'USD' });
  const target = (item: Account) => ({ kind: 'card', card: item }) as const;
  assert.equal(methodFor(target(one), bank, [bank, one]), 'repayment');
  assert.equal(methodFor(target(one), bank, [bank, one, two]), 'transfer');
  assert.equal(methodFor(target(one), cash, [bank, cash, one]), 'transfer');
  assert.equal(methodFor(target(one), two, [bank, one, two]), null);
  assert.equal(methodFor(target(dollar), bank, [bank, dollar]), 'repayment');
  assert.equal(methodFor(target(dollar), bank, [bank, dollar, one]), null);
  assert.equal(methodFor({ kind: 'bank', bank, cards: [one, two] }, cash, [bank, cash, one, two]), null);
  // 美元帳戶還美元卡要能付到小數，信用卡還款只收整數。
  const own = { ...dollar, linkedBankId: 'usd' };
  assert.equal(methodFor(target(own), usd, [usd, own]), 'transfer');
  assert.deepEqual([decimalsOf('transfer', 'USD'), decimalsOf('repayment', 'USD'), decimalsOf('transfer', 'TWD')], [2, 0, 0]);
  assert.deepEqual(payersFor(target(one), [cash, account('other'), bank, one, two]).map(({ id }) => id), ['bank', 'other', 'wallet']);
});

test('還完剩多少：多張照欠款比例分，外幣寫出卡片那一邊，多繳是負的', () => {
  const same = () => 1;
  assert.deepEqual(previewShares([payable('a', 300), payable('b', 100)], 200, 'TWD', same)?.map(({ amount, left }) => [amount, left]), [[150, 150], [50, 50]]);
  assert.equal(previewShares([payable('a', 300), payable('b', 100)], 1, 'TWD', same), null);
  assert.deepEqual(previewShares([payable('a', 300)], 320, 'TWD', same)?.[0].left, -20);
  const [share] = previewShares([payable('d', 314, { currency: 'USD', debtInCardCurrency: 10 })], 157, 'TWD', () => 1 / 31.4)!;
  assert.deepEqual([share.inCard, share.left, share.estimated], [5, 5, true]);
  assert.equal(previewShares([payable('a', 0.3, { currency: 'USD', debtInCardCurrency: 0.3 })], 0.1, 'USD', same)?.[0].left, 0.2);
});

test('超過欠款與欠款剛好被別人改過，都看得出來', () => {
  const cards = [payable('a', 300), payable('b', 100)];
  assert.equal(overpaid(cards, 400), 0);
  assert.equal(overpaid(cards, 401), 1);
  assert.equal(sameDebts(cards, [cards[1], cards[0]]), true);
  assert.equal(sameDebts(cards, [cards[0]]), false);
  assert.equal(sameDebts(cards, [cards[0], payable('b', 90)]), false);
});

test('防重複的識別碼：同一份內容用同一個，改過就換新的，改回來又是原本那個', () => {
  const refOf = createRefs();
  const content = { payer: 'bank', cardId: null, date: '2026-12-25', amount: 1000 };
  const first = refOf(content);
  assert.match(first.id, /^[0-9a-f]{32}$/);
  assert.equal(refOf({ ...content }), first);
  for (const change of [{ amount: 999 }, { date: '2026-12-24' }, { payer: 'other' }, { cardId: 'one' }]) assert.notEqual(refOf({ ...content, ...change }).id, first.id);
  assert.equal(refOf(content).id, first.id);
  assert.notEqual(createRefs()(content).id, first.id); // 重新打開表單是另一次還款
});

test('期初餘額：外幣可以有兩位小數，台幣、日圓只能是整數；沒動到的舊小數不擋', () => {
  const problem = (currency: string, initial: string) => problemOf({ ...valuesOf(account('a', { currency })), initial })?.text;
  assert.equal(problem('USD', '1,234.56'), undefined);
  assert.equal(problem('USD', '-0.29'), undefined);
  assert.equal(problem('USD', '1.234'), 'ui.accounts.repay.amountCents');
  for (const currency of ['TWD', 'JPY']) assert.equal(problem(currency, '100.5'), 'ui.accounts.form.initialWhole');
  const old = valuesOf(account('old', { currency: 'TWD', initialBalance: 100.5 }));
  assert.equal(problemOf({ ...old, name: '新名稱' }, old), null);
  const dollar = valuesOf(account('usd', { currency: 'USD', initialBalance: 100.5 }));
  assert.equal(problemOf({ ...dollar, currency: 'TWD' }, dollar)?.text, 'ui.accounts.form.initialWhole');
});
