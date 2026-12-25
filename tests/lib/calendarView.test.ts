import assert from 'node:assert/strict';
import test from 'node:test';
import { anchorOf, buildDays, firstDay, fitSum, plannedExpense, summarize, weeksWith, type CalendarPayload } from '../../components/features/calendar/model.ts';
import { getCalendarRange, listCalendarDates } from '../../lib/calendarDates.ts';

const TODAY = '2026-12-24';
const recurring = (date: string, amount: number, more = {}) => ({ id: `recurring:${date}`, date, kind: 'recurring' as const, type: 'expense', note: '', currency: 'TWD', amount, ...more });
const payload: CalendarPayload = {
  anchor: TODAY, view: 'month', range: { from: '2026-11-30', to: '2027-01-10' }, timezone: 'Asia/Taipei', today: TODAY,
  events: [
    recurring('2026-12-20', 300), recurring('2026-12-28', 1200), recurring('2026-12-29', 50, { currency: 'USD', id: 'usd' }), recurring('2026-12-30', 68500, { type: 'income', id: 'in' }),
    { id: 'dividend:1', date: '2026-12-05', kind: 'dividend', type: 'dividend', note: '' }, { id: 'transaction:1', date: '2026-12-05', kind: 'transaction', type: 'expense', note: '房租', amount: 900 },
    { id: 'transaction:2', date: '2026-12-31', kind: 'transaction', type: 'expense', note: '跨年', amount: 400 },
  ],
  dailyTotals: { '2026-11-30': { income: 0, expense: 9999 }, '2026-12-05': { income: 100, expense: 900 }, '2026-12-06': { income: 0, expense: 10 }, '2026-12-31': { income: 0, expense: 400 } },
};
const inside = (date: string) => date.startsWith('2026-12');
const days = buildDays(listCalendarDates(payload.range), payload, inside);

test('每天的項目照交易、股利、固定收支排，深淺只看這個月', () => {
  const day = days.find(({ date }) => date === '2026-12-05')!;
  assert.deepEqual(day.events.map(({ kind }) => kind), ['transaction', 'dividend']);
  assert.equal(day.level, 5);
  assert.equal(days[0].level, 0, '別的月份花再多也不影響這個月的深淺');
  assert.equal(days[0].expense, 9999, '金額照樣看得到');
});

test('已經花的和預計的分開算，外幣的固定收支不直接相加', () => {
  const totals = summarize(days.filter(({ date }) => inside(date)), TODAY);
  assert.equal(totals.expense, 910);
  assert.equal(totals.income, 100);
  assert.deepEqual(totals.ahead, { count: 3, amount: 1600, foreign: 1 });
  assert.deepEqual(totals.aheadIncome, { count: 1, amount: 68500, foreign: 0 });
  assert.equal(totals.due, 1, '到期了還沒入帳');
  assert.equal(plannedExpense(days.find(({ date }) => date === '2026-12-29')!), 0);
});

test('月曆只畫有這個月的那幾週', () => {
  const month = (anchor: string) => weeksWith(listCalendarDates(getCalendarRange(anchor, 'month')!), (date) => date.slice(0, 7) === anchor.slice(0, 7)).length;
  assert.equal(month('2026-12-05'), 35);
  assert.equal(month('2026-02-05'), 35);
  assert.equal(month('2027-02-05'), 28);
  assert.equal(month('2026-08-05'), 42);
});

test('同一段期間裡換日子不必重讀；換到前後一段時選今天或第一天', () => {
  assert.equal(anchorOf('2026-12-05', 'month', TODAY), TODAY);
  assert.equal(anchorOf('2026-11-20', 'month', TODAY), '2026-11-01');
  assert.equal(anchorOf('2026-12-27', 'week', TODAY), TODAY);
  assert.equal(anchorOf('2026-12-28', 'week', TODAY), '2026-12-28');
  assert.equal(firstDay('2026-12-01', 'month', TODAY), TODAY);
  assert.equal(firstDay('2026-11-01', 'month', TODAY), '2026-11-01');
  assert.equal(firstDay('2026-12-17', 'week', TODAY), '2026-12-14');
});

test('格子裡的金額一定寫得出來：先寫完整，再縮小字，最後才用萬、億', () => {
  assert.deepEqual(fitSum(663, '−', 60, 12), { text: '−663', size: 12 });
  const narrow = fitSum(18185, '−', 36, 12)!;
  assert.equal(narrow.text, '−18,185', '縮小就放得下時不改成萬');
  assert.ok(narrow.size >= 9 && narrow.size < 12);
  assert.equal(fitSum(123456789, '−', 36, 12)!.text, '−1.23億');
  for (const value of [1, 999, 18185, 999_999, 12_345_678, 9_876_543_210]) for (const room of [10, 24, 36]) for (const size of [12, 24]) {
    const shown = fitSum(value, '+', room, size)!;
    assert.ok(shown.text.length > 1 && shown.size > 0, `${value} 在 ${room} 寬不見了`);
  }
  assert.equal(fitSum(663, '−', 36, 12, true)!.text, '•••••', '隱藏金額時不露出數字');
  assert.equal(fitSum(663, '−', -4, 12), null, '還沒量好就先不寫');
});
