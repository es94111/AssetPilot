import assert from 'node:assert/strict';
import test from 'node:test';

import { acceptBudgets, BudgetConflict, saveBudgets } from '../../lib/budgetSave';
import { ApiResponseError } from '../../lib/clientApi';
import type { LedgerApi } from '../../lib/saveOnce';

type Row = { id: string; categoryId: string | null; amount: number };

function server(rows: Row[], failAt = 0) {
  const state = { rows, calls: 0 };
  const api: LedgerApi = {
    get: async () => structuredClone(state.rows),
    send: async (method, url, body) => {
      state.calls += 1;
      const row = body as Row;
      if (method === 'POST') state.rows.push({ id: `n${state.calls}`, categoryId: row.categoryId, amount: row.amount });
      else state.rows = state.rows.flatMap((old) => (url.endsWith(`/${old.id}`) ? (method === 'DELETE' ? [] : [{ ...old, amount: row.amount }]) : [old]));
      if (state.calls === failAt) throw new TypeError('斷線');
      return { ok: true };
    },
  };
  return { state, api };
}

test('存到一半斷線，再按一次接著存完，不會重複', async () => {
  const { state, api } = server([{ id: 'a', categoryId: null, amount: 40000 }], 2);
  const wanted = new Map([['', 45000], ['food', 12000], ['bus', 3000]]), seen = new Map([['', 40000]]);
  await assert.rejects(saveBudgets(api, '2026-12', wanted, seen), TypeError);
  await saveBudgets(api, '2026-12', wanted, seen).catch(async (error) => {
    // 斷線那一筆其實有存到，和打開時不同，但已經是要的金額，不算衝突。
    assert.fail(String(error));
  });
  assert.deepEqual(state.rows.map((row) => [row.categoryId, row.amount]), [[null, 45000], ['food', 12000], ['bus', 3000]]);
  assert.equal(state.calls, 3);
});

test('別處剛改過就先停下來，看過以後才蓋過去', async () => {
  const { state, api } = server([{ id: 'a', categoryId: 'food', amount: 9000 }, { id: 'b', categoryId: 'bus', amount: 1000 }]);
  const wanted = new Map([['food', 12000], ['bus', 2000], ['play', 500]]), seen = new Map([['food', 8000], ['bus', 1000], ['play', 300]]);
  const conflicts = async () => {
    const error = await saveBudgets(api, '2026-12', wanted, seen).then(() => null, (reason: unknown) => reason);
    assert.ok(error instanceof BudgetConflict);
    assert.deepEqual(error.rows, [{ categoryId: 'food', amount: 9000 }, { categoryId: 'play', amount: 0 }]);
    return error;
  };
  await conflicts();
  const conflict = await conflicts(); // 沒有選就再按一次，還是要問
  assert.equal(state.calls, 0);
  acceptBudgets(seen, conflict);
  await saveBudgets(api, '2026-12', wanted, seen);
  assert.deepEqual(state.rows.map((row) => row.amount), [12000, 2000, 500]);
});

test('讀完到送出之間才被改掉，一樣停下來問', async () => {
  const row = { id: 'a', categoryId: 'food', amount: 8000, updatedAt: 5 }, sent: unknown[] = [];
  const api: LedgerApi = {
    get: async () => [{ ...row }],
    send: async (_method, _url, body) => {
      sent.push(body);
      if ((body as { expectedUpdatedAt: number }).expectedUpdatedAt === 5) Object.assign(row, { amount: 9000, updatedAt: 6 });
      throw new ApiResponseError(409, '', 'OptimisticLockConflict');
    },
  };
  await assert.rejects(saveBudgets(api, '2026-12', new Map([['food', 12000]]), new Map([['food', 8000]])), (error) => error instanceof BudgetConflict && error.rows[0].amount === 9000);
  assert.deepEqual(sent, [{ categoryId: 'food', amount: 12000, yearMonth: '2026-12', expectedUpdatedAt: 5 }]);
});
