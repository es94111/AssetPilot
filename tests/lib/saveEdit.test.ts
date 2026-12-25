import assert from 'node:assert/strict';
import test from 'node:test';

import { ApiResponseError } from '../../lib/clientApi';
import { EditConflict, removeEdit, saveEdit } from '../../lib/saveEdit';
import type { LedgerApi } from '../../lib/saveOnce';

type Row = { id: string; name: string; updatedAt: number | null; posted?: string };

/** 和伺服器一樣核對版本。lose 是下一次會存好、但回應不見。 */
function server(row: Row | null) {
  const state = { row, lose: false, sent: [] as unknown[] };
  const api: LedgerApi = {
    get: async () => (state.row ? [{ ...state.row }] : []),
    send: async (method, _url, body) => {
      const { expectedUpdatedAt, ...fields } = body as { expectedUpdatedAt?: number } & Partial<Row>;
      state.sent.push(expectedUpdatedAt);
      if (!state.row) throw new ApiResponseError(404, '不存在', 'NotFound');
      if (expectedUpdatedAt !== undefined && expectedUpdatedAt !== state.row.updatedAt) throw new ApiResponseError(409, '改過了', 'OptimisticLockConflict');
      state.row = method === 'DELETE' ? null : { ...state.row, ...fields, updatedAt: (state.row.updatedAt ?? 0) + 1 };
      if (state.lose) { state.lose = false; throw new TypeError('斷線'); }
      return { ok: true };
    },
  };
  const target = (base: Row, sent?: string) => ({ api, url: '/x', base, contents: (item: Row) => [item.name], sent: sent === undefined ? null : [sent] });
  return { state, target };
}
const opened: Row = { id: 'a', name: '房租', updatedAt: 5 };

test('別的地方改了內容，不會蓋掉，也不會刪掉', async () => {
  const { state, target } = server({ ...opened, name: '房租（新）', updatedAt: 6 });
  const conflict = (error: unknown) => error instanceof EditConflict && (error.latest as Row).name === '房租（新）';
  await assert.rejects(saveEdit(target(opened), { name: '我改的' }, ['我改的']), conflict);
  await assert.rejects(removeEdit(target(opened)), conflict);
  assert.equal(state.row?.name, '房租（新）');
  // 看過現在的內容以後，仍然要用自己改的。
  await saveEdit(target({ ...state.row! }), { name: '我改的' }, ['我改的']);
  assert.equal(state.row?.name, '我改的');
});

test('只是自動入帳換了版本，不必問使用者', async () => {
  const { state, target } = server({ ...opened, updatedAt: 9, posted: '2026-12-01' });
  await saveEdit(target(opened), { name: '我改的' }, ['我改的']);
  assert.deepEqual([state.row?.name, state.row?.posted, state.sent], ['我改的', '2026-12-01', [5, 9]]);
  await removeEdit(target(opened)).catch((error) => assert.ok(error instanceof EditConflict)); // 名稱已經不同
  await removeEdit(target({ ...opened, name: '我改的' }));
  assert.equal(state.row, null);
});

test('沒收到回應後再按一次：已經存好就算好，改了內容也不會說是別人改的', async () => {
  const { state, target } = server({ ...opened });
  state.lose = true;
  await assert.rejects(saveEdit(target(opened), { name: '甲' }, ['甲']), TypeError);
  await saveEdit(target(opened, '甲'), { name: '甲' }, ['甲']);
  assert.equal(state.row?.updatedAt, 6);
  await saveEdit(target(opened, '甲'), { name: '乙' }, ['乙']);
  assert.equal(state.row?.name, '乙');
});

test('已經不在了：刪除算好了，修改要說', async () => {
  const { target } = server(null);
  await removeEdit(target(opened));
  await assert.rejects(saveEdit(target(opened), { name: '甲' }, ['甲']), (error) => error instanceof ApiResponseError && error.status === 404);
});

test('沒有版本的舊資料不送版本', async () => {
  const { state, target } = server({ ...opened, updatedAt: null });
  await saveEdit(target({ ...opened, updatedAt: null }), { name: '甲' }, ['甲']);
  assert.deepEqual([state.sent, state.row?.name], [[undefined], '甲']);
});
