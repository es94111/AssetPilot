// tests/lib/clientApiOffline.test.ts — fetch 錯誤分類回歸測試（PWA 離線記帳）
import assert from 'node:assert/strict';
import test from 'node:test';
import { ApiResponseError, BAD_REPLY, LEDGER_GONE, TIMEOUT_MS, apiGet, apiGetPersonal, apiPost, isNetworkError, isUncertain } from '../../lib/clientApi.ts';

test('apiGetPersonal 不帶目前的共享帳本標頭', async () => {
  const windowDescriptor = Object.getOwnPropertyDescriptor(globalThis, 'window');
  const originalFetch = globalThis.fetch;
  const seenHeaders: Headers[] = [];
  Object.defineProperty(globalThis, 'window', {
    configurable: true,
    value: { localStorage: { getItem: () => 'shared-ledger' } },
  });
  globalThis.fetch = (async (_input: RequestInfo | URL, init?: RequestInit) => {
    seenHeaders.push(new Headers(init?.headers));
    return new Response('{}', { status: 200 });
  }) as typeof fetch;
  try {
    await apiGet('/api/accounts');
    await apiGetPersonal('/api/accounts');
    assert.equal(seenHeaders[0].get('x-ledger-id'), 'shared-ledger');
    assert.equal(seenHeaders[1].has('x-ledger-id'), false);
  } finally {
    globalThis.fetch = originalFetch;
    if (windowDescriptor) Object.defineProperty(globalThis, 'window', windowDescriptor);
    else delete (globalThis as unknown as Record<string, unknown>).window;
  }
});

test('isNetworkError 僅將 fetch 連線層 TypeError 判為網路錯誤，不信任 navigator.onLine', () => {
  const descriptor = Object.getOwnPropertyDescriptor(globalThis, 'navigator');
  Object.defineProperty(globalThis, 'navigator', {
    configurable: true,
    value: { onLine: false },
  });
  try {
    assert.equal(isNetworkError(new TypeError('Failed to fetch')), true);
    assert.equal(isNetworkError(new Error('帳戶不存在或無權限')), false);
    assert.equal(isNetworkError(new Error('HTTP 409')), false);
  } finally {
    if (descriptor) Object.defineProperty(globalThis, 'navigator', descriptor);
    else delete (globalThis as unknown as Record<string, unknown>).navigator;
  }
});

test('200 但內容不是 JSON 算失敗，寫入的呼叫端會當成不知道有沒有做完；204 沒有內容是正常的', async () => {
  const windowDescriptor = Object.getOwnPropertyDescriptor(globalThis, 'window');
  const originalFetch = globalThis.fetch;
  Object.defineProperty(globalThis, 'window', { configurable: true, value: { localStorage: { getItem: () => null } } });
  const answer = (reply: () => Response) => { globalThis.fetch = (async () => reply()) as typeof fetch; };
  try {
    for (const html of ['<html>請先登入無線網路</html>', '', '{"id":"a"']) {
      answer(() => new Response(html, { status: 200 }));
      for (const call of [() => apiGet('/api/x'), () => apiPost('/api/x', {})]) {
        await assert.rejects(call, (error: ApiResponseError) => error instanceof ApiResponseError && error.status === 502 && error.code === BAD_REPLY && !isNetworkError(error));
      }
    }
    answer(() => new Response(null, { status: 204 }));
    assert.deepEqual(await apiPost('/api/x', {}), {});
    answer(() => new Response('<html>', { status: 503 }));
    await assert.rejects(() => apiGet('/api/x'), (error: ApiResponseError) => error.status === 503);
  } finally {
    globalThis.fetch = originalFetch;
    if (windowDescriptor) Object.defineProperty(globalThis, 'window', windowDescriptor);
    else delete (globalThis as unknown as Record<string, unknown>).window;
  }
});

test('帳本不在了不能當成那一筆已經刪掉：伺服器都回 404，只有說明不同', async () => {
  const windowDescriptor = Object.getOwnPropertyDescriptor(globalThis, 'window');
  const originalFetch = globalThis.fetch;
  Object.defineProperty(globalThis, 'window', { configurable: true, value: { localStorage: { getItem: () => 'shared-ledger' }, dispatchEvent: () => true } });
  const failure = async (url: string, error: string) => {
    globalThis.fetch = (async () => new Response(JSON.stringify({ error }), { status: 404 })) as typeof fetch;
    return apiPost(url, {}).then(() => null, (reason: ApiResponseError) => [reason.status, reason.code, reason.message]);
  };
  try {
    const gone = '找不到帳本或沒有存取權';
    assert.deepEqual(await failure('/api/stock-transactions/batch-delete?a=1', gone), [403, LEDGER_GONE, gone]);
    assert.deepEqual(await failure('/api/transactions/1', '交易不存在'), [404, '交易不存在', '交易不存在']);
    // 帳本管理本來就在問那一本還在不在。
    assert.deepEqual(await failure('/api/ledgers/1/members', gone), [404, gone, gone]);
  } finally {
    globalThis.fetch = originalFetch;
    if (windowDescriptor) Object.defineProperty(globalThis, 'window', windowDescriptor);
    else delete (globalThis as unknown as Record<string, unknown>).window;
  }
});

test('一直沒有回應時不再等，當成沒收到回應；本來就比較久的不設上限', async (t) => {
  const windowDescriptor = Object.getOwnPropertyDescriptor(globalThis, 'window');
  const originalFetch = globalThis.fetch;
  Object.defineProperty(globalThis, 'window', { configurable: true, value: { localStorage: { getItem: () => null }, dispatchEvent: () => true } });
  const signals = new Map<string, AbortSignal | null | undefined>();
  globalThis.fetch = ((url: string, init?: RequestInit) => new Promise((_, reject) => {
    signals.set(url, init?.signal);
    init?.signal?.addEventListener('abort', () => reject(new DOMException('aborted', 'AbortError')));
  })) as typeof fetch;
  t.mock.timers.enable({ apis: ['setTimeout'] });
  try {
    const saving = apiPost('/api/transactions', { amount: 1 }).catch((error) => error);
    t.mock.timers.tick(TIMEOUT_MS - 1);
    assert.equal(signals.get('/api/transactions')?.aborted, false);
    t.mock.timers.tick(1);
    const error = await saving;
    assert.equal(isNetworkError(error) && isUncertain(error), true);
    for (const url of ['/api/transactions/receipt-ocr', '/api/transactions/import', '/api/accounts/import', '/api/stocks/batch-fetch']) {
      void apiPost(url, {});
      assert.equal(signals.get(url), undefined, url);
    }
  } finally {
    t.mock.timers.reset();
    globalThis.fetch = originalFetch;
    if (windowDescriptor) Object.defineProperty(globalThis, 'window', windowDescriptor);
    else delete (globalThis as unknown as Record<string, unknown>).window;
  }
});
