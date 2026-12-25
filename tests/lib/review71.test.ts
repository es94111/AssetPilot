// tests/lib/review71.test.ts — 審查 71 找到的問題，修好以前會失敗
import assert from 'node:assert/strict';
import test from 'node:test';

import { createOnce, type LedgerApi } from '../../lib/saveOnce';

test('修改沒收到回應後改回原本的內容，帳上也要是原本的，不能說存好了卻留著中間那次', async () => {
  type Row = { id: string; amount: number };
  let rows: Row[] = [], lose = true;
  const api: LedgerApi = {
    get: async () => structuredClone(rows),
    send: async (method, _url, body) => {
      if (method === 'POST') rows.push({ id: 'n1', ...(body as { amount: number }) });
      else rows = rows.map((row) => ({ ...row, ...(body as { amount: number }) }));
      if (lose) throw new TypeError('Failed to fetch'); // 伺服器已經做完，回應不見
      return { id: 'n1' };
    },
  };
  const save = createOnce<Row, { amount: number }>({ api, url: '/x', matches: (row, body) => row.amount === body.amount });
  await assert.rejects(save({ amount: 100 }));
  await assert.rejects(save({ amount: 200 }));
  lose = false;
  await save({ amount: 100 });
  assert.deepEqual(rows.map(({ amount }) => amount), [100]);
});
