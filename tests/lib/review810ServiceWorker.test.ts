import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const source = readFileSync(new URL('../../public/sw.js', import.meta.url), 'utf8');
const origin = 'https://assetpilot.invalid';
const href = (request: string | { url: string }) => new URL(typeof request === 'string' ? request : request.url, origin).href;

/** 同一個網站的 Cache Storage 由新舊兩版共用。回應的標頭和 Go 伺服器實際送出的相同。 */
function browser() {
  const stores = new Map<string, Map<string, Response>>();
  let online = true, build = 'v1';
  const caches = {
    open: async (name: string) => {
      if (!stores.has(name)) stores.set(name, new Map());
      const store = stores.get(name)!;
      return {
        put: async (request: string | { url: string }, response: Response) => { store.set(href(request), response); },
        add: async (url: string) => { store.set(href(url), await fetch(url)); },
      };
    },
    match: async (request: string | { url: string }) => {
      for (const store of stores.values()) { const hit = store.get(href(request)); if (hit) return hit.clone(); }
    },
    keys: async () => [...stores.keys()],
    delete: async (name: string) => stores.delete(name),
  };
  const fetch = async (request: string | { url: string }) => {
    if (!online) throw new TypeError('Failed to fetch');
    const { pathname } = new URL(href(request));
    const cache = pathname === '/offline' ? 's-maxage=31536000' : pathname.startsWith('/icons/') ? 'public, max-age=86400, stale-while-revalidate=604800'
      : pathname.startsWith('/_next/static/') ? 'public, max-age=31536000, immutable' : pathname === '/dashboard' ? 'private, no-cache, no-store, max-age=0, must-revalidate' : 'public, max-age=0';
    const response = new Response(`${build} ${pathname}`, { headers: { 'Cache-Control': cache, Vary: 'Accept-Encoding' } });
    Object.defineProperty(response, 'type', { value: 'basic' });
    return response;
  };
  function start(version: string) {
    const handlers = new Map<string, (event: object) => void>();
    let skipped = 0, claimed = 0;
    vm.runInNewContext(source.replace("const VERSION = 'dev';", `const VERSION = '${version}';`), {
      URL, Response, caches, fetch,
      self: {
        location: { origin }, addEventListener: handlers.set.bind(handlers),
        skipWaiting: async () => { skipped++; }, clients: { claim: async () => { claimed++; } }, registration: {},
      },
    });
    const emit = async (name: string, event: object = {}) => {
      const pending: Promise<unknown>[] = [];
      let answer: Promise<Response> | undefined;
      handlers.get(name)!({ waitUntil: (task: Promise<unknown>) => pending.push(task), respondWith: (task: Promise<Response>) => { answer = task; }, ...event });
      const response = await answer;
      await Promise.all(pending);
      return response;
    };
    return {
      update: async () => { await emit('install'); await emit('activate'); assert.deepEqual([skipped, claimed], [1, 1]); },
      get: async (url: string, mode = 'same-origin') => (await emit('fetch', { request: { method: 'GET', mode, url: origin + url } }))?.text(),
    };
  }
  return { start, stores, setOnline: (value: boolean) => { online = value; }, deploy: (name: string) => { build = name; } };
}

test('安裝後離線：導覽看到離線說明頁，圖示與靜態檔讀得到', async () => {
  const page = browser();
  const sw = page.start('8.1.0-a');
  await sw.update();
  assert.equal(await sw.get('/dashboard', 'navigate'), 'v1 /dashboard');
  await sw.get('/_next/static/app.js');
  page.setOnline(false);
  assert.equal(await sw.get('/dashboard', 'navigate'), 'v1 /offline');
  assert.equal(await sw.get('/offline', 'navigate'), 'v1 /offline');
  for (const url of ['/icons/icon-192-v9.png', '/icons/icon-512-v9.png', '/icons/maskable-512-v9.png', '/icons/badge-96.png', '/logo.svg', '/favicon.svg', '/manifest.webmanifest', '/_next/static/app.js']) {
    assert.equal(await sw.get(url), `v1 ${url}`);
  }
  assert.equal(await sw.get('/_next/static/other.js'), '', '沒存過的靜態檔回 504');
});

test('舊版換成新版：清掉舊快取，離線頁是新內容；連續更新離線頁也會換', async () => {
  const page = browser();
  await page.start('8.0.1-a').update();
  page.deploy('v2');
  const next = page.start('8.1.0-b');
  await next.update();
  assert.deepEqual([...page.stores.keys()], ['assetpilot-shell-8.1.0-b']);
  page.setOnline(false);
  assert.equal(await next.get('/finance/transactions', 'navigate'), 'v2 /offline');
  page.setOnline(true);
  page.deploy('v3');
  await next.get('/dashboard', 'navigate');
  page.setOnline(false);
  assert.equal(await next.get('/dashboard', 'navigate'), 'v3 /offline');
});
