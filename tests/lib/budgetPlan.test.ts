import assert from 'node:assert/strict';
import test from 'node:test';

import { budgetChanges, budgetPace, bySeverity, headline, isFixedName, roundSuggestion, shiftMonth, usualSpend, type HeadlineInput, type PaceInput } from '../../lib/budgetPlan.ts';

const home = (over: Partial<HeadlineInput> & { total?: number; fixedLeft?: number }): HeadlineInput => {
  const { total = 45000, fixedLeft = 1200, ...rest } = over;
  const expense = rest.expense ?? 35000;
  return { current: true, daysInMonth: 31, daysLeft: 8, expense, daily: [expense], budget: { total, fixedLeft, left: total - expense - fixedLeft, perDay: 1100 }, ...rest };
};

test('主數字和首頁相同：還能花的要先扣掉固定支出，超出時不扣', () => {
  assert.deepEqual(headline(home({})), { kind: 'left', amount: 8800, perDay: 1100 });
  assert.deepEqual(headline(home({ expense: 44500 })), { kind: 'willOver', amount: 700 });
  assert.deepEqual(headline(home({ expense: 46000 })), { kind: 'over', amount: 1000 });
  assert.equal(headline(home({ budget: null })), null);
});

test('先記好的未來支出也算進去，不會寫出「還能花」負數', () => {
  // 到今天花了 35,000，另外先記了下週的 8,000 或 12,000。
  assert.deepEqual(headline(home({ expense: 43000, daily: [35000] })), { kind: 'left', amount: 800, perDay: 1100 });
  assert.deepEqual(headline(home({ expense: 44500, daily: [35000] })), { kind: 'willOver', amount: 700 });
  assert.deepEqual(headline(home({ expense: 47000, daily: [35000] })), { kind: 'over', amount: 2000 });
});

test('過去的月份只比預算，還沒到的月份看可以花多少', () => {
  assert.deepEqual(headline(home({ current: false, daysLeft: 0, fixedLeft: 0 })), { kind: 'pastUnder', amount: 10000 });
  assert.deepEqual(headline(home({ current: false, daysLeft: 0, fixedLeft: 0, expense: 46000 })), { kind: 'pastOver', amount: 1000 });
  assert.deepEqual(headline(home({ current: false, daysLeft: 31, expense: 0, daily: [], fixedLeft: 18000 })), { kind: 'future', amount: 27000 });
});

const pace = (over: Partial<PaceInput>) => budgetPace({ amount: 12000, used: 6000, phase: 'current', day: 15, days: 30, fixedPosted: 0, fixedLeft: 0, ...over });

test('照這個速度會不會超出', () => {
  assert.equal(pace({}).state, 'ok');
  assert.equal(pace({ used: 7100 }).state, 'ok'); // 只比平均多一點，不提醒
  assert.deepEqual([pace({ used: 9000 }).state, pace({ used: 9000 }).excess], ['fast', 6000]);
  assert.equal(pace({ used: 9000, day: 3 }).state, 'ok'); // 月初還看不出來
  assert.equal(pace({ used: 11900, day: 30 }).state, 'ok'); // 最後一天沒有「照這個速度」
  // 已經付掉的固定支出不會再付一次，不能拿來推估。
  assert.equal(pace({ used: 8000, fixedPosted: 5000 }).state, 'ok');
});

test('超出、剛好花完、固定支出還沒付', () => {
  assert.deepEqual(pace({ used: 12001 }), { state: 'over', left: -1, excess: 1, percent: 101 });
  assert.deepEqual(pace({ used: 12000 }), { state: 'done', left: 0, excess: 0, percent: 100 });
  assert.equal(pace({ used: 11999 }).percent, 99); // 還沒花完不能寫 100%
  assert.deepEqual([pace({ used: 11000, fixedLeft: 1500 }).state, pace({ used: 11000, fixedLeft: 1500 }).excess], ['short', 500]);
  assert.equal(pace({ used: 24000 }).percent, 200);
});

test('固定支出的分類不比進度', () => {
  const rent = pace({ amount: 20000, used: 16800, fixedPosted: 16800, day: 5 });
  assert.equal(rent.state, 'fixed');
  assert.equal(rent.today, undefined);
  assert.equal(pace({ used: 11000, named: isFixedName('房租/房貸'), day: 6 }).state, 'fixed');
  assert.equal(isFixedName('餐飲'), false);
});

test('過去與未來的月份不推估', () => {
  assert.equal(pace({ used: 11000, phase: 'past' }).state, 'ok');
  assert.equal(pace({ used: 11000, phase: 'past' }).today, undefined);
  assert.equal(pace({ used: 0, phase: 'future', day: 0 }).state, 'ok');
});

test('需要看的排前面', () => {
  const rows = [{ id: 'ok', amount: 9000, pace: pace({}) }, { id: 'rent', amount: 20000, pace: pace({ named: true }) }, { id: 'over', amount: 100, pace: pace({ used: 13000 }) }, { id: 'fast', amount: 5, pace: pace({ used: 9000 }) }];
  assert.deepEqual(rows.sort(bySeverity).map((row) => row.id), ['over', 'fast', 'ok', 'rent']);
});

test('建議金額取中間的月份，四捨五入到百位', () => {
  assert.equal(usualSpend([5200, 6900, 5600]), 5600);
  assert.equal(usualSpend([5200, 6900]), 6050);
  assert.equal(usualSpend([]), 0);
  assert.equal(roundSuggestion(5649), 5600);
  assert.equal(roundSuggestion(130), 100);
  assert.equal(roundSuggestion(42), 40);
  assert.equal(roundSuggestion(2), 10);
  assert.equal(roundSuggestion(0), 0);
  assert.equal(shiftMonth('2027-01', -1), '2026-12');
  assert.equal(shiftMonth('2026-12', 1), '2027-01');
});

test('設定預算只送有變的，存到一半再存一次不會重複新增', () => {
  const rows = [{ id: 'a', categoryId: null, amount: 45000 }, { id: 'b', categoryId: 'food', amount: 12000 }, { id: 'c', categoryId: 'fun', amount: 3000 }];
  const wanted = new Map([['', 46000], ['food', 12000], ['fun', 0], ['bus', 2500], ['gift', 0]]);
  assert.deepEqual(budgetChanges(rows, wanted), [
    { kind: 'update', categoryId: null, amount: 46000, before: 45000, id: 'a' },
    { kind: 'remove', categoryId: 'fun', amount: 0, before: 3000, id: 'c' },
    { kind: 'create', categoryId: 'bus', amount: 2500, before: 0 },
  ]);
  const saved = [{ id: 'a', categoryId: null, amount: 46000 }, { id: 'b', categoryId: 'food', amount: 12000 }, { id: 'd', categoryId: 'bus', amount: 2500 }];
  assert.deepEqual(budgetChanges(saved, wanted), []);
});
