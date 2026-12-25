// tests/lib/sentryPrivacy.test.ts — Web／伺服器端 Sentry 隱私遮蔽驗證。

import assert from 'node:assert/strict';
import test from 'node:test';
import {
  SENTRY_DATA_COLLECTION,
  parseSentryTracesSampleRate,
  scrubSentryBreadcrumb,
  scrubSentryEvent,
  scrubSentrySpan,
  stripUrlQueryAndFragment,
} from '../../lib/sentryPrivacy.ts';

test('dataCollection 完整關閉自動收集類別', () => {
  assert.equal(SENTRY_DATA_COLLECTION.userInfo, false);
  assert.equal(SENTRY_DATA_COLLECTION.cookies, false);
  assert.deepEqual(SENTRY_DATA_COLLECTION.httpHeaders, {
    request: false,
    response: false,
  });
  assert.deepEqual(SENTRY_DATA_COLLECTION.httpBodies, []);
  assert.equal(SENTRY_DATA_COLLECTION.urlQueryParams, false);
  assert.equal(SENTRY_DATA_COLLECTION.databaseQueryData, false);
  assert.equal(SENTRY_DATA_COLLECTION.stackFrameVariables, false);
  assert.equal(SENTRY_DATA_COLLECTION.frameContextLines, 0);
});

test('stripUrlQueryAndFragment 只留路徑', () => {
  assert.equal(
    stripUrlQueryAndFragment('https://asset.example/transactions?q=薪水#top'),
    'https://asset.example/transactions',
  );
  assert.equal(stripUrlQueryAndFragment('/api/config'), '/api/config');
  assert.equal(stripUrlQueryAndFragment('/login#reset'), '/login');
});

test('scrubSentryEvent 移除身分、cookie、機敏標頭、query 與內文', () => {
  const event = scrubSentryEvent({
    user: { id: 'u1', email: 'user@example.com', ip_address: '203.0.113.9' },
    request: {
      url: 'https://asset.example/transactions?keyword=secret#frag',
      headers: {
        Authorization: 'Bearer secret-token',
        Cookie: 'authToken=secret',
        'Set-Cookie': 'authToken=secret',
        'X-Api-Key': 'secret',
        'Content-Type': 'application/json',
      },
      cookies: { authToken: 'secret' },
      data: { amount: 12345, note: 'private' },
      query_string: 'keyword=secret',
      fragment: 'frag',
    },
    breadcrumbs: [
      {
        category: 'console',
        message: '[setup] token: secret',
        data: { arguments: ['[setup] token: secret'] },
      },
      {
        category: 'http',
        data: {
          url: 'https://asset.example/api/transactions?q=secret',
          'http.query': 'q=secret',
          'http.fragment': 'frag',
          status_code: 500,
        },
      },
    ],
  });

  assert.equal(event.user, undefined);
  assert.equal(event.request?.url, 'https://asset.example/transactions');
  assert.deepEqual(event.request?.headers, {
    'Content-Type': 'application/json',
  });
  assert.equal(event.request?.cookies, undefined);
  assert.equal(event.request?.data, undefined);
  assert.equal(event.request?.query_string, undefined);
  assert.equal(event.request?.fragment, undefined);
  assert.equal(event.breadcrumbs?.length, 1);
  assert.deepEqual(event.breadcrumbs?.[0]?.data, {
    url: 'https://asset.example/api/transactions',
    status_code: 500,
  });
});

test('scrubSentryBreadcrumb 與 scrubSentrySpan 清除 query／fragment／user 屬性', () => {
  const breadcrumb = scrubSentryBreadcrumb({
    data: { 'http.query': 'q=secret', 'url.full': '/reports?month=2026-12' },
  });
  assert.deepEqual(breadcrumb?.data, { 'url.full': '/reports' });

  // console 麵包屑整筆丟棄（啟動 log 可能含一次性初始化憑證）。
  assert.equal(
    scrubSentryBreadcrumb({
      category: 'console',
      message: '[setup] token: secret',
      data: { arguments: ['[setup] token: secret'] },
    }),
    null,
  );

  const span = scrubSentrySpan({
    name: 'GET /api/transactions?q=secret',
    attributes: {
      'http.query': 'q=secret',
      'url.full': 'https://asset.example/api/transactions?q=secret',
      'user.id': 'u1',
      'http.response.status_code': 200,
    },
  });
  assert.equal(span.name, 'GET /api/transactions');
  assert.deepEqual(span.attributes, {
    'url.full': 'https://asset.example/api/transactions',
    'http.response.status_code': 200,
  });
});

test('換頁記錄、來源標頭與效能描述不保留登入回呼或邀請參數', () => {
  const event = scrubSentryEvent({
    request: { headers: { Referer: 'https://asset.example/login?returnTo=private', 'X-Ledger-Id': 'personal:private' } },
    breadcrumbs: [{
      category: 'navigation',
      data: { from: '/app/google-callback?code=private#frag', to: '/settings/ledgers?invite=private' },
    }],
  });
  assert.deepEqual(event.request.headers, { Referer: 'https://asset.example/login' });
  assert.deepEqual(event.breadcrumbs[0].data, { from: '/app/google-callback', to: '/settings/ledgers' });
  const span = scrubSentrySpan({ description: 'POST /api/app/auth-ticket?deviceNonce=private#frag' });
  assert.equal(span.description, 'POST /api/app/auth-ticket');
});

test('parseSentryTracesSampleRate 預設與夾值', () => {
  assert.equal(parseSentryTracesSampleRate(undefined), 0.1);
  assert.equal(parseSentryTracesSampleRate(''), 0.1);
  assert.equal(parseSentryTracesSampleRate('not-a-number'), 0.1);
  assert.equal(parseSentryTracesSampleRate('0.25'), 0.25);
  assert.equal(parseSentryTracesSampleRate('2'), 1);
  assert.equal(parseSentryTracesSampleRate('-1'), 0);
});


test('DOM 麵包屑整筆丟棄（aria-label 可能含財務明細）', () => {
  assert.equal(
    scrubSentryBreadcrumb({
      category: 'ui.click',
      message: 'button[aria-label="編輯 餐飲 2026-12-13 NT$1,234"]',
    }),
    null,
  );
});

test('span 的 DOM selector 屬性與描述被移除', () => {
  const span = scrubSentrySpan({
    op: 'ui.interaction.click',
    description: 'button[aria-label="編輯 餐飲 NT$1,234"]',
    data: {
      'browser.web_vital.inp.target':
        'button[aria-label="編輯 餐飲 NT$1,234"]',
      'http.method': 'GET',
    },
  });
  assert.equal(span.description, 'ui.interaction.click');
  assert.equal(span.data?.['browser.web_vital.inp.target'], undefined);
  assert.equal(span.data?.['http.method'], 'GET');
});
