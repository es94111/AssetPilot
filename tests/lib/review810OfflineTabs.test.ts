import assert from 'node:assert/strict';
import test from 'node:test';

type Queue = typeof import('../../lib/clientOfflineQueue');
const AUTH = 'assetpilot.offlineQueue.auth';
let loads = 0;

/** 同一個瀏覽器的多個分頁：共用 localStorage 與登入 Cookie，storage 事件只送給其他分頁。 */
class Browser {
  cookie: string | null = null;
  store = new Map<string, string>();
  tabs: Tab[] = [];
  events: Array<{ from: Tab | null; key: string | null }> = [];
  asking: Array<{ tab: Tab; answer: (reply: unknown) => void }> = [];
  current: Tab | null = null;
  constructor() {
    const fetch = (url: string) => new Promise((answer, fail) => {
      if (url === '/api/users/me') this.asking.push({ tab: this.current!, answer });
      else fail(new TypeError('offline'));
    });
    for (const [name, value] of Object.entries({ navigator: { onLine: true }, fetch })) {
      Object.defineProperty(globalThis, name, { value, configurable: true, writable: true });
    }
  }
  change(key: string | null, value?: string) {
    if (key === null) this.store.clear();
    else if (value === undefined) { if (!this.store.delete(key)) return; } else this.store.set(key, value);
    this.events.push({ from: this.current, key });
  }
  /** 送完所有事件、回答「我是誰」並完成重新整理。超過上限就是無限重新整理。 */
  async settle() {
    for (let step = 0; ; step += 1) {
      assert.ok(step < 200, '停不下來：分頁互相觸發重新整理');
      const event = this.events.shift();
      if (event) {
        for (const tab of this.tabs) if (tab !== event.from) tab.run(() => tab.emit('storage', { key: event.key }));
        continue;
      }
      const question = this.asking.shift();
      if (question) {
        const id = this.cookie;
        question.tab.run(() => question.answer({ ok: Boolean(id), json: async () => ({ id }) }));
        await new Promise((next) => setImmediate(next)); // 這個分頁接下來的程式都在這裡執行完
        continue;
      }
      const waiting = this.tabs.find((tab) => tab.reloading);
      if (!waiting) return;
      await waiting.open();
    }
  }
}

class Tab {
  reloads = 0;
  reloading = false;
  queue!: Queue;
  private stop = () => {};
  private handlers = new Map<string, Set<(event: unknown) => void>>();
  private browser: Browser;
  window: object;
  constructor(browser: Browser) {
    this.browser = browser;
    browser.tabs.push(this);
    this.window = {
      location: { reload: () => { this.reloads += 1; this.reloading = true; } },
      localStorage: {
        get length() { return browser.store.size; },
        key: (index: number) => [...browser.store.keys()][index] ?? null,
        getItem: (key: string) => browser.store.get(key) ?? null,
        setItem: (key: string, value: string) => browser.change(key, value),
        removeItem: (key: string) => browser.change(key),
      },
      addEventListener: (type: string, handler: (event: unknown) => void) => { this.handlers.set(type, (this.handlers.get(type) ?? new Set()).add(handler)); },
      removeEventListener: (type: string, handler: (event: unknown) => void) => { this.handlers.get(type)?.delete(handler); },
      dispatchEvent: (event: { type: string }) => { this.emit(event.type, event); return true; },
    };
  }
  emit(type: string, event: unknown) { for (const handler of [...this.handlers.get(type) ?? []]) handler(event); }
  run<T>(work: () => T): T {
    this.browser.current = this;
    Object.defineProperty(globalThis, 'window', { value: this.window, configurable: true, writable: true });
    return work();
  }
  /** 重新載入網頁：記憶體全部重來，由伺服器（Cookie）決定是誰。沒有登入就是登入頁。 */
  async open(loginPage = false) {
    this.reloading = false;
    this.run(() => this.stop());
    this.stop = () => {};
    this.handlers.clear();
    this.run(() => undefined);
    this.queue = await import(`../../lib/clientOfflineQueue.ts?load=${loads += 1}`) as Queue;
    const user = loginPage ? null : this.browser.cookie;
    this.run(() => {
      if (!user) return this.queue.setOfflineQueueUser(null, { broadcast: false });
      this.queue.setOfflineQueueUser(user);
      this.stop = this.queue.startOfflineSync(() => {});
    });
  }
  /** 和 LoginClient 的 enterApp 相同：先通知登出，再進入 App。 */
  async signIn(user: string, prompt = false) {
    this.browser.cookie = user;
    this.run(() => this.queue.notifyOfflineQueueLogout());
    // 真實情況：App 還要載入頁面並向伺服器確認身分，其他分頁早就收到登出訊號。
    if (!prompt) await this.browser.settle();
    await this.open();
  }
  signOut() { this.browser.cookie = null; this.run(() => this.queue.notifyOfflineQueueLogout()); }
  user() { return this.queue.boundUserId(); }
}

async function openTabs(user: string | null, count = 3) {
  const browser = new Browser();
  browser.cookie = user;
  const tabs = Array.from({ length: count }, () => new Tab(browser));
  for (const tab of tabs) await tab.open();
  await browser.settle();
  assert.deepEqual(tabs.map((tab) => tab.reloads), tabs.map(() => 0), '同一人開多個分頁不該重新整理');
  for (const tab of tabs) tab.reloads = 0;
  return { browser, tabs };
}

test('登出：其他分頁各重新整理一次就停在登入頁；同一人再登入恢復自己的佇列', async () => {
  const { browser, tabs: [a, b, c] } = await openTabs('u1');
  a.run(() => a.queue.enqueueOffline('transaction', { amount: 7 }));
  await browser.settle();
  b.signOut();
  await b.open();
  await browser.settle();
  assert.deepEqual([a.reloads, c.reloads, a.user(), c.user()], [1, 1, null, null]);
  await b.signIn('u1');
  await browser.settle();
  assert.deepEqual([a.reloads, c.reloads], [1, 1], '停在登入頁的分頁不再重新整理');
  assert.equal(b.run(() => b.queue.getQueue().length), 1);
});

test('換人登入：舊分頁重新整理後變成新的人，不會互相觸發', async () => {
  const { browser, tabs: [a, b, c] } = await openTabs('u1');
  a.run(() => a.queue.enqueueOffline('transaction', { amount: 7 }));
  b.signOut();
  await b.signIn('u2');
  await browser.settle();
  assert.deepEqual([a.user(), b.user(), c.user()], ['u2', 'u2', 'u2']);
  assert.ok(a.reloads <= 2 && c.reloads <= 2, `${a.reloads} ${c.reloads}`);
  assert.equal(a.run(() => a.queue.getQueue().length), 0);
  assert.ok(![...browser.store.keys()].some((key) => key.endsWith('.u1')));
});

test('localStorage.clear()：確認是同一人就不重新整理', async () => {
  const { browser, tabs } = await openTabs('u1');
  browser.current = null;
  browser.change(null);
  await browser.settle();
  assert.deepEqual(tabs.map((tab) => [tab.reloads, tab.user()]), tabs.map(() => [0, 'u1']));
  assert.equal(JSON.parse(browser.store.get(AUTH)!).userId, 'u1');
});

// 備份、還原等操作會請人重新登入。另一個分頁正在填的內容和還沒送出的帳都要留著。
test('同一人在另一個分頁再登入一次：不重新整理，沒存的內容和佇列都還在', async () => {
  const draft = 'assetpilot.transactionDraft.v1.u1';
  for (const prompt of [false, true]) {
    const { browser, tabs: [a, b] } = await openTabs('u1', 2);
    a.run(() => a.queue.enqueueOffline('transaction', { amount: 7 }));
    browser.store.set(draft, JSON.stringify({ ledgerId: 'x', savedAt: Date.now() }));
    await b.open(true);
    await b.signIn('u1', prompt);
    await browser.settle();
    assert.deepEqual([a.user(), a.reloads], ['u1', 0]);
    assert.ok(browser.store.has(draft));
    assert.equal(a.run(() => a.queue.getQueue().length), 1);
  }
});

test('確認身分的途中又換了人：仍要重新整理，不會用前一次的答案', async () => {
  const { browser, tabs: [a, b] } = await openTabs('u1', 2);
  a.run(() => a.queue.enqueueOffline('transaction', { amount: 7 }));
  await browser.settle();
  b.run(() => b.queue.notifyOfflineQueueLogout()); // 同一人重新登入
  const event = browser.events.shift()!;
  a.run(() => a.emit('storage', { key: event.key }));
  assert.equal(a.user(), null, '確認以前不能同步');
  browser.change(AUTH, JSON.stringify({ userId: 'u2' })); // 回應還沒到，又換成別人
  const question = browser.asking.shift()!;
  a.run(() => question.answer({ ok: true, json: async () => ({ id: 'u1' }) }));
  await new Promise((next) => setImmediate(next));
  assert.equal(a.user(), null);
  browser.cookie = 'u2';
  await browser.settle();
  assert.deepEqual([a.user(), a.reloads], ['u2', 1]);
  assert.equal(a.run(() => a.queue.getQueue().length), 0);
});
