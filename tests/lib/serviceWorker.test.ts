import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const source = readFileSync(new URL('../../public/sw.js', import.meta.url), 'utf8');
const origin = 'https://assetpilot.invalid';

/** 執行實際的事件處理器。網路、快取和開啟分頁都只寫入測試紀錄。 */
function worker() {
  const handlers = new Map<string, (event: object) => void>();
  const cached: string[] = [], opened: string[] = [], notified: string[] = [];
  const path = (request: string | Request) => new URL(typeof request === 'string' ? request : request.url, origin).pathname;
  const put = (request: string | Request) => { cached.push(path(request)); };
  vm.runInNewContext(source, {
    URL, Response,
    self: {
      location: { origin },
      addEventListener: handlers.set.bind(handlers),
      skipWaiting() {},
      clients: { matchAll: async () => [], openWindow: (url: string) => opened.push(url) },
      registration: { showNotification: (_: string, options: { data: { url: string } }) => notified.push(options.data.url) },
    },
    caches: { open: async () => ({ put, add: async (url: string) => put(url) }), match: async () => undefined },
    fetch: async (request: string | Request) => {
      const url = path(request);
      const policy = url === '/logo.svg' ? 'private, max-age=300' : url === '/favicon.svg' ? 'max-age=0, No-Store' : 'public';
      return { ok: true, status: 200, type: 'basic', redirected: url === '/offline', headers: new Headers({ 'Cache-Control': policy }), clone() { return this; } };
    },
  });
  async function emit(name: string, event: object) {
    const pending: Promise<unknown>[] = [];
    const waitUntil = (task: Promise<unknown>) => pending.push(task);
    handlers.get(name)!({ waitUntil, respondWith: waitUntil, ...event });
    await Promise.all(pending);
  }
  return { emit, cached, opened, notified };
}

test('安裝、重新驗證與導覽只快取公開且未轉址的資源', async () => {
  const { emit, cached } = worker();
  await emit('install', {});
  assert.ok(cached.includes('/icons/icon-192-v9.png'));
  for (const url of ['/offline', '/logo.svg', '/favicon.svg', '/api/users/me', '/dashboard', '/_next/static/app.js']) {
    const mode = ['/offline', '/dashboard'].includes(url) ? 'navigate' : 'same-origin';
    await emit('fetch', { request: { method: 'GET', mode, url: origin + url } });
  }
  assert.ok(cached.includes('/_next/static/app.js'));
  assert.deepEqual(cached.filter(url => !url.startsWith('/icons/') && !url.startsWith('/_next/static/')), ['/manifest.webmanifest']);
});

test('推播送達與點擊時都驗證站內路徑，舊通知也適用', async () => {
  const { emit, notified, opened } = worker();
  for (const url of ['/settings/notifications', 'https://other.invalid/', '//other.invalid/', '/\t/other.invalid/']) {
    await emit('push', { data: { json: () => ({ url }) } });
    await emit('notificationclick', { notification: { data: { url }, close() {} } });
  }
  assert.deepEqual(notified, ['/settings/notifications', '/dashboard', '/dashboard', '/dashboard']);
  assert.deepEqual(opened, notified.map(url => origin + url));
});
