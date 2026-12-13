// tests/lib/sentryPrivacy.test.ts — Web／伺服器端 Sentry 隱私遮蔽驗證。
// 執行方式：npm run test:sentry-privacy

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

test('parseSentryTracesSampleRate 預設與夾值', () => {
  assert.equal(parseSentryTracesSampleRate(undefined), 0.1);
  assert.equal(parseSentryTracesSampleRate(''), 0.1);
  assert.equal(parseSentryTracesSampleRate('not-a-number'), 0.1);
  assert.equal(parseSentryTracesSampleRate('0.25'), 0.25);
  assert.equal(parseSentryTracesSampleRate('2'), 1);
  assert.equal(parseSentryTracesSampleRate('-1'), 0);
});

import {
  buildSentryIngestUrl,
  buildSentryTunnelForwardHeaders,
  parseSentryEnvelopeDsn,
} from '../../lib/sentryTunnel.ts';

test('tunnel 轉送標頭不含 IP／Cookie／Authorization', () => {
  const headers = buildSentryTunnelForwardHeaders(
    new Headers({
      'user-agent': 'TestBrowser/1.0',
      'x-forwarded-for': '203.0.113.9',
      'cf-connecting-ip': '203.0.113.9',
      cookie: 'authToken=secret',
      authorization: 'Bearer secret',
    }),
  );
  assert.equal(headers['user-agent'], 'TestBrowser/1.0');
  assert.equal(headers['Content-Type'], 'application/x-sentry-envelope');
  for (const name of Object.keys(headers)) {
    assert.ok(
      !['x-forwarded-for', 'cf-connecting-ip', 'cookie', 'authorization'].includes(
        name.toLowerCase(),
      ),
      `不應轉送 ${name}`,
    );
  }
});

test('tunnel envelope DSN 解析與 ingest URL 推導', () => {
  const dsn = 'https://publickey@o123.ingest.de.sentry.io/456';
  const body = new TextEncoder().encode(
    `${JSON.stringify({ dsn, sent_at: '2026-12-13T00:00:00Z' })}\n{"type":"event"}\n{}`,
  );
  assert.equal(parseSentryEnvelopeDsn(body), dsn);
  assert.equal(parseSentryEnvelopeDsn(new TextEncoder().encode('not json')), null);

  const ingest = buildSentryIngestUrl(dsn);
  assert.ok(ingest?.startsWith('https://o123.ingest.de.sentry.io/api/456/envelope/?'));
  assert.ok(ingest?.includes('sentry_key=publickey'));
  assert.equal(buildSentryIngestUrl('not-a-dsn'), null);
  assert.equal(buildSentryIngestUrl('https://o123.ingest.de.sentry.io/456'), null);
});

test('tunnel 不轉送 Referer，DSN 路徑前綴保留', () => {
  const headers = buildSentryTunnelForwardHeaders(
    new Headers({ referer: 'https://asset.example/transactions?q=secret' }),
  );
  assert.equal(headers.referer, undefined);
  assert.equal(headers.Referer, undefined);

  const ingest = buildSentryIngestUrl(
    'https://publickey@sentry.example.com/sentry/456',
  );
  assert.ok(
    ingest?.startsWith('https://sentry.example.com/sentry/api/456/envelope/?'),
  );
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
