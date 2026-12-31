// tests/lib/startCard.test.ts — 首頁的引導卡：剛做完哪一件、小圖從哪一站飛、預算存哪幾個月、餘額怎麼換算
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import type { Account } from '../../components/features/accounts/model.ts';
import { budgetMonths, doneBefore, justDone, openingBalance, pocketOf, restingFilm, type Seen } from '../../components/features/home/start/model.ts';
import type { HomeStart } from '../../types/api.ts';

const list = (...done: string[]): HomeStart => ({ card: 'list', name: 'list', steps: { budget: done.includes('budget'), balance: done.includes('balance'), recurring: done.includes('recurring') } });
const saw = (start: HomeStart, owner = 'me'): Seen => ({ owner, start, worth: 0 });

test('只有剛做完的那一件會演，重新整理、換人登入、什麼都沒變時不演', () => {
  assert.equal(justDone(saw({ card: 'start' }), 'me', list()), 'recorded');
  assert.equal(justDone(saw(list()), 'me', list('budget')), 'budget');
  assert.equal(justDone(saw(list('budget')), 'me', list('budget', 'recurring')), 'recurring'); // 不必照順序做
  assert.equal(justDone(saw(list()), 'me', list('budget', 'balance')), 'balance'); // 一次兩件只演最後一件
  assert.equal(justDone(saw(list('budget', 'balance')), 'me', { ...list('budget', 'balance', 'recurring'), card: 'done' }), 'recurring');
  assert.equal(justDone(null, 'me', list('budget')), null);
  assert.equal(justDone(saw(list(), 'other'), 'me', list('budget')), null);
  assert.equal(justDone(saw(list('budget')), 'me', list('budget')), null);
  assert.equal(justDone(saw(list('budget')), 'me', list()), null); // 換月以後預算要重設
  assert.equal(justDone(saw({ card: 'start' }), 'me', { ...list('budget', 'balance', 'recurring'), card: 'done' }), null);
  assert.equal(justDone(saw({ card: 'start' }), 'me', { card: 'back', name: 'x', lastDate: '2026-08-20' }), null);
});

test('沒有剛做完的事，圖停在最後做完的那一段；飛機從做這件事以前的那一站出發', () => {
  assert.equal(restingFilm({ card: 'start' }), 'start');
  assert.equal(restingFilm(list()), 'recorded');
  assert.equal(restingFilm(list('budget')), 'budget');
  assert.equal(restingFilm(list('budget', 'recurring')), 'recurring');
  assert.equal(restingFilm({ ...list('budget', 'balance', 'recurring'), card: 'done' }), 'done');
  for (const [film, start, before] of [['start', undefined, 0], ['recorded', list(), 0], ['budget', list('budget'), 1], ['balance', list('balance'), 1], ['recurring', list('budget', 'recurring'), 2], ['done', list('budget', 'balance', 'recurring'), 3], ['back', undefined, 0]] as const) {
    assert.equal(doneBefore(film, start?.steps), before, film);
  }
});

test('App 打包了每一種會用到的小圖', () => {
  const cards = Object.keys(JSON.parse(readFileSync(new URL('../../shared/guide/cards.json', import.meta.url), 'utf8')));
  assert.deepEqual(cards.sort(), ['back', 'balance', 'budget', 'done', 'recorded', 'recurring', 'start']);
});

test('月底剩五天以內，預算連下個月一起設', () => {
  assert.deepEqual(budgetMonths('2026-12', 6), ['2026-12']);
  assert.deepEqual(budgetMonths('2026-12', 5), ['2026-12', '2027-01']);
  assert.deepEqual(budgetMonths('2026-09', 1), ['2026-09', '2026-10']);
});

const account = (id: string, change: Partial<Account> = {}) => ({ id, category: 'bank', currency: 'TWD', isActive: true, balance: 0, initialBalance: 0, ...change }) as Account;

test('現在有多少錢：填在台幣的現金，沒有就用第一個銀行或電子錢包', () => {
  const cash = account('cash', { category: 'cash' });
  assert.equal(pocketOf([account('bank'), cash])?.id, 'cash');
  assert.equal(pocketOf([account('card', { category: 'credit_card' }), account('stock', { category: 'securities' }), account('pay', { category: 'virtual_wallet' }), account('bank')])?.id, 'pay');
  for (const change of [{ category: 'cash', currency: 'USD' }, { category: 'cash', isActive: false }, { category: 'credit_card' }]) assert.equal(pocketOf([account('x', change)]), null);
  assert.equal(pocketOf([]), null);
});

test('填的是現在的金額：記過的收支要扣回去，存完餘額才會剛好是填的數字', () => {
  for (const [balance, initialBalance, now] of [[-120, 0, 5000], [-120, null, 0], [880, 1000, 880], [500, 200, 0]] as const) {
    const next = openingBalance({ balance, initialBalance }, now);
    assert.equal(next + (balance - (initialBalance ?? 0)), now);
  }
  assert.equal(openingBalance({ balance: -120, initialBalance: 0 }, 5000), 5120);
});
