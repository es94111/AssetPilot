import assert from 'node:assert/strict';
import test from 'node:test';

import { aiLinks, linkUrl } from '../../components/features/settings/connect/aiLinks';
import { createSecretOnce } from '../../components/features/settings/connect/createSecret';
import { reasonOf } from '../../components/features/settings/connect/reason';
import { ApiResponseError } from '../../lib/clientApi';
import type { LedgerApi } from '../../lib/saveOnce';

interface Row { id: string; name: string }

/** lose：下一次新增會建好，但回應不見。 */
function server(rows: Row[] = []) {
  const state = { rows, lose: null as Error | null, blank: false, log: [] as string[] };
  let next = 0;
  const api: LedgerApi = {
    get: async () => ({ tokens: structuredClone(state.rows) }),
    send: async (method, url, body) => {
      state.log.push(`${method} ${url}`);
      if (method === 'DELETE') { state.rows = state.rows.filter(({ id }) => !url.endsWith(`/${id}`)); return { success: true }; }
      const id = `n${++next}`;
      state.rows.push({ id, name: (body as Row).name });
      if (state.lose) { const error = state.lose; state.lose = null; throw error; }
      return state.blank ? { id } : { id, secret: `s-${id}` };
    },
  };
  return { state, create: createSecretOnce<Row, { id: string; secret: string }>({ api, url: '/x', rows: (reply) => reply.tokens, matches: (row, body) => row.name === body.name, secretOf: ({ secret }) => secret }) };
}

test('沒收到回應再試一次：拿不到內容的那個會刪掉，本來就有的同名權杖不動', async () => {
  for (const lost of [new TypeError('Failed to fetch'), new ApiResponseError(502, 'bad gateway')]) {
    const { state, create } = server([{ id: 'old', name: '家裡' }]);
    state.lose = lost;
    await assert.rejects(create({ name: '家裡' }));
    assert.equal(state.rows.length, 2);
    // 改了名稱再送，也要刪掉剛才那一個。
    assert.equal((await create({ name: '公司' })).secret, 's-n2');
    assert.deepEqual(state.rows.map(({ id }) => id), ['old', 'n2']);
    assert.deepEqual(state.log, ['POST /x', 'DELETE /x/n1', 'POST /x']);
  }
});

test('回應裡沒有權杖不算成功；伺服器明確拒絕時不會刪任何東西', async () => {
  const { state, create } = server();
  state.blank = true;
  await assert.rejects(create({ name: '家裡' }));
  state.blank = false;
  await create({ name: '家裡' });
  assert.equal(state.rows.length, 1);
  const full = server([{ id: 'old', name: '家裡' }]);
  full.state.lose = new ApiResponseError(400, '最多 20 個');
  await assert.rejects(full.create({ name: '家裡' }));
  await full.create({ name: '家裡' }).catch(() => {});
  assert.equal(full.state.log.some((line) => line.startsWith('DELETE')), false);
});

test('沒送到的原因，狀態碼優先，再看伺服器的訊息', () => {
  for (const [code, error, want] of [
    [302, '', 'redirect'], [401, 'HTTP 401', 'refused'], [404, 'HTTP 404', 'missing'], [408, '', 'slow'], [422, '', 'rejected'], [503, 'HTTP 503', 'broken'],
    [null, 'Webhook 請求逾時', 'slow'], [null, 'x509: certificate has expired', 'certificate'], [null, 'connection refused', 'unreachable'], [null, '', 'unreachable'],
  ] as const) assert.equal(reasonOf(code, error), want, `${code} ${error}`);
});

test('AI 工具的清單：最近用過的在前面，撤銷和到期的憑證不算連著', () => {
  const base = { allowCreate: false, allowUpdateNote: false, expiresAt: null };
  const links = aiLinks(
    [{ clientId: 'https://chatgpt.com/oauth/a.json', clientName: 'ChatGPT', allowCreate: true, allowUpdateNote: false, firstConnectedAt: '2026-01-01T00:00:00Z', lastUsedAt: '2026-12-01T00:00:00Z' }],
    [
      { ...base, id: 'c1', name: '桌機', status: 'active', createdAt: '2026-12-20T00:00:00Z', lastUsedAt: null },
      { ...base, id: 'c2', name: '舊的', status: 'revoked', createdAt: '2026-12-21T00:00:00Z', lastUsedAt: null },
      { ...base, id: 'c3', name: '到期', status: 'expired', createdAt: '2026-12-21T00:00:00Z', lastUsedAt: null },
    ],
  );
  assert.deepEqual(links.map(({ name }) => name), ['桌機', 'ChatGPT']);
  assert.equal(linkUrl(links[1]), '/api/user/mcp-oauth-connections/https%3A%2F%2Fchatgpt.com%2Foauth%2Fa.json');
  assert.equal(linkUrl(links[0]), '/api/user/mcp-credentials/c1');
});
