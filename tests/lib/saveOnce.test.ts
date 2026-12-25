import assert from 'node:assert/strict';
import test from 'node:test';

import { ApiResponseError, TIMEOUT_MS } from '../../lib/clientApi';
import { createOnce, isUnsure, ledgerApi, UnclearReply, type LedgerApi } from '../../lib/saveOnce';

type Row = { id: string; name: string; type?: string };
type Body = Omit<Row, 'id'>;

/** 假的伺服器。lose 是下一次新增會記好、但回應不見。 */
function server(rows: Row[] = []) {
  const state = { rows, lose: null as Error | null, reject: null as Error | null, log: [] as string[] };
  const api: LedgerApi = {
    get: async () => structuredClone(state.rows),
    send: async (method, url, body) => {
      state.log.push(method);
      if (state.reject) { const error = state.reject; state.reject = null; throw error; }
      if (method === 'DELETE') state.rows = state.rows.filter((row) => !url.endsWith(`/${row.id}`));
      else if (method === 'PUT') state.rows = state.rows.map((row) => (url.endsWith(`/${row.id}`) ? { ...row, ...(body as Body) } : row));
      else state.rows.push({ id: `n${state.log.length}`, ...(body as Body) });
      if (state.lose) { const error = state.lose; state.lose = null; throw error; }
      return { id: state.rows.at(-1)?.id };
    },
  };
  return { state, api, once: (canUpdate?: (a: Body, b: Body) => boolean) => createOnce<Row, Body>({ api, url: '/x', matches: (row, body) => row.name === body.name, canUpdate }) };
}

const LOST = [new TypeError('Failed to fetch'), new ApiResponseError(504, 'timeout'), new UnclearReply()];

test('回應不見時重試，不會變成兩筆', async () => {
  for (const lost of LOST) {
    const { state, once } = server([{ id: 'old', name: '旅遊' }]); // 本來就有同名的
    const save = once();
    state.lose = lost;
    await assert.rejects(save({ name: '旅遊' }));
    assert.notEqual(await save({ name: '旅遊' }), 'old');
    assert.equal(state.rows.length, 2);
    assert.deepEqual(state.log, ['POST']);
  }
});

test('回應不見之後改了內容，改到同一筆上', async () => {
  const { state, once } = server();
  const save = once();
  state.lose = new TypeError();
  await assert.rejects(save({ name: '旅遊' }));
  await save({ name: '京都' });
  assert.deepEqual(state.rows.map((row) => row.name), ['京都']);
});

test('不能直接改的內容，刪掉重新新增', async () => {
  const { state, once } = server();
  const save = once((a, b) => a.type === b.type);
  state.lose = new TypeError();
  await assert.rejects(save({ name: '薪水', type: 'expense' }));
  await save({ name: '薪水', type: 'income' });
  assert.deepEqual(state.rows.map((row) => row.type), ['income']);
});

test('真的沒有存到時才重新新增；伺服器拒絕的可以直接再送', async () => {
  const { state, once } = server();
  const save = once();
  state.reject = new TypeError();
  await assert.rejects(save({ name: '旅遊' }));
  state.reject = new ApiResponseError(400, '名稱太長');
  await assert.rejects(save({ name: '旅遊' }));
  await save({ name: '旅遊' });
  assert.equal(state.rows.length, 1);
});

test('分清楚沒存和不確定', () => {
  assert.ok(LOST.every(isUnsure));
  for (const status of [400, 403, 404, 409, 422, 429]) assert.equal(isUnsure(new ApiResponseError(status, '')), false);
});

test('等太久沒有回應，當成不確定，表單不會一直鎖著', async (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  t.mock.method(globalThis, 'fetch', (_url: string, init: RequestInit) => new Promise((_resolve, reject) => {
    init.signal!.addEventListener('abort', () => reject(new DOMException('aborted', 'AbortError')));
  }));
  const sent = assert.rejects(ledgerApi('a').send('POST', '/api/recurring', {}), isUnsure);
  t.mock.timers.tick(TIMEOUT_MS);
  await sent;
});

/** 認得 clientRef 的伺服器。late 是還在路上的第一次新增，下一次新增送到之前才寫好。 */
function refServer({ replaces = false } = {}) {
  const state = { rows: [] as (Row & { updatedAt: number })[], late: null as (Body & { clientRef: string }) | null, log: [] as string[], refs: new Set<string>(), times: [] as number[] };
  const insert = ({ name, type, clientRef }: Body & { clientRef: string }) => {
    if (state.rows.some((row) => row.id === clientRef)) return false;
    state.rows.push({ id: clientRef, name, type, updatedAt: 1 });
    return true;
  };
  const api: LedgerApi = {
    get: async () => structuredClone(state.rows),
    send: async (method, _url, sent) => {
      const body = sent as Body & { clientRef: string; clientRefAt: number; expectedUpdatedAt?: number };
      state.refs.add(body.clientRef);
      state.times.push(body.clientRefAt);
      state.log.push(method);
      if (method === 'POST' && state.log.length === 1) {
        state.late = body;
        throw new ApiResponseError(504, 'timeout');
      }
      if (state.late) { insert(state.late); state.late = null; }
      const row = state.rows.find(({ id }) => id === body.clientRef)!;
      if (method === 'PUT') {
        if (body.expectedUpdatedAt !== row?.updatedAt) throw new ApiResponseError(409, '', 'OptimisticLockConflict');
        Object.assign(row, { name: body.name, updatedAt: row.updatedAt + 1 });
        return { ok: true };
      }
      const inserted = insert(body);
      if (!inserted && replaces) row.name = body.name;
      return { id: body.clientRef, inserted, ...(replaces ? { current: true } : {}) };
    },
  };
  return { state, save: createOnce<Row, Body>({ api, url: '/x', matches: (row, body) => row.name === body.name }) };
}

test('第一次在重試的那一刻才存好，仍然只有一筆，內容是最後送出的', async () => {
  for (const [replaces, name, log] of [[false, '旅遊', ['POST', 'POST']], [false, '京都', ['POST', 'POST', 'PUT']], [true, '京都', ['POST', 'POST']]] as const) {
    const { state, save } = refServer({ replaces });
    await assert.rejects(save({ name: '旅遊' }));
    await save({ name });
    assert.deepEqual(state.rows.map((row) => row.name), [name]);
    assert.deepEqual(state.log, log);
    assert.equal(state.refs.size, 1);
    assert.match([...state.refs][0], /^[a-f0-9]{32}$/);
    assert.ok(state.times.every((time, i) => !i || time > state.times[i - 1]), '後送的時間一定比較大');
  }
});

test('換內容時版本剛好變了，重讀一次再送；一直在變就停下來', async () => {
  const row = { id: 'n', name: '', updatedAt: 1 };
  let moves = 1, puts = 0;
  const api: LedgerApi = {
    get: async () => (row.name ? [{ ...row }] : []),
    send: async (method, _url, body) => {
      const { name, expectedUpdatedAt } = body as Body & { expectedUpdatedAt: number };
      if (method === 'POST') { row.name = name; throw new TypeError(); }
      puts += 1;
      if (moves-- > 0) row.updatedAt += 1;
      if (expectedUpdatedAt !== row.updatedAt) throw new ApiResponseError(409, '', 'OptimisticLockConflict');
      row.name = name;
      return { ok: true };
    },
  };
  const save = createOnce<Row, Body>({ api, url: '/x', matches: (now, body) => now.name === body.name });
  await assert.rejects(save({ name: '旅遊' }));
  await save({ name: '京都' });
  assert.deepEqual([row.name, puts], ['京都', 2]);
  moves = 99;
  await assert.rejects(save({ name: '大阪' }), (error) => error instanceof ApiResponseError && error.status === 409);
  assert.deepEqual([row.name, puts], ['京都', 5]);
});

test('舊的伺服器不收新的種類，刪掉重新新增', async () => {
  const { state, api } = server();
  const strict: LedgerApi = { ...api, send: (method, url, body) => {
    if (method !== 'PUT') return api.send(method, url, body);
    state.log.push('PUT');
    return Promise.reject(new ApiResponseError(400, '類型不可變更', 'ValidationError'));
  } };
  const save = createOnce<Row, Body>({ api: strict, url: '/x', matches: (row, body) => row.name === body.name, canUpdate: (a, b) => a.type === b.type });
  state.lose = new TypeError();
  await assert.rejects(save({ name: '薪水', type: 'expense' }));
  await assert.rejects(save({ name: '', type: 'expense' })); // 種類沒有變，就是內容不對，不能刪掉
  assert.equal(state.rows.length, 1);
  await save({ name: '薪水', type: 'income' });
  assert.deepEqual(state.rows.map((row) => row.type), ['income']);
  assert.deepEqual(state.log, ['POST', 'PUT', 'PUT', 'DELETE', 'POST']);
});
