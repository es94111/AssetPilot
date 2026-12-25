// tests/lib/referenceData.test.ts — 帳戶、分類、標籤共用一份：只發一次請求、改過就重讀、換人換帳本不留上一份
import assert from 'node:assert/strict';
import test from 'node:test';

const target = new EventTarget();
Object.defineProperty(globalThis, 'window', {
  configurable: true,
  value: { localStorage: { getItem: () => null }, addEventListener: target.addEventListener.bind(target), dispatchEvent: target.dispatchEvent.bind(target) },
});
const calls: string[] = [];
let answer: (path: string) => Response | Promise<Response> = () => Response.json([]);
globalThis.fetch = (async (input: string) => { calls.push(input); return answer(input); }) as typeof fetch;

const { apiPost, notifyDataChanged } = await import('../../lib/clientApi.ts');
const { forgetAccounts, forgetReference, loadReference, readAccounts, referenceKey, rememberedReference, watchReference } = await import('../../lib/referenceData.ts');
const named = (name: string) => () => Response.json([{ name }]);
const count = (path: string) => calls.filter((call) => call === path).length;

test('清單和表單同時要，只發一次請求，拿到同一份', async () => {
  answer = named('甲');
  const key = referenceKey('u1', 'book');
  const [a, b] = await Promise.all([loadReference(key), loadReference(key)]);
  assert.equal(a, b);
  assert.equal(rememberedReference(key), a);
  assert.deepEqual(['/api/accounts', '/api/categories', '/api/tags'].map(count), [1, 1, 1]);
});

test('改了分類就重讀，看著的畫面會收到；正在路上的舊內容不算數', async () => {
  const key = referenceKey('u1', 'book');
  let release = () => {};
  const held = new Promise<void>((resolve) => { release = resolve; });
  answer = async () => { await held; return Response.json([{ name: '舊的' }]); };
  const early = loadReference(key);
  answer = named('新的');
  let told = 0;
  const stop = watchReference(() => { told += 1; });
  await apiPost('/api/categories', { name: '新的' });
  release();
  assert.equal((await early).accounts[0].name, '新的');
  assert.equal(rememberedReference(key)?.categories[0].name, '新的');
  assert.equal(told, 1);
  stop();
});

test('讀取失敗時留著上次的，標籤讀不到不影響帳戶與分類', async () => {
  const key = referenceKey('u1', 'book');
  answer = () => Response.json({ error: 'x' }, { status: 500 });
  await assert.rejects(loadReference(key));
  assert.equal(rememberedReference(key)?.accounts[0].name, '新的');
  const other = referenceKey('u1', 'book2');
  answer = (path) => (path === '/api/tags' ? Response.json({}, { status: 500 }) : Response.json([{ name: '乙' }]));
  const data = await loadReference(other);
  assert.deepEqual([data.accounts[0].name, data.tags], ['乙', null]);
  assert.equal(rememberedReference(key), null, '換了帳本就不留上一本');
});

test('登出或換人後不留上一位的，晚回來的也不要', async () => {
  const key = referenceKey('u1', 'book');
  answer = named('甲');
  await loadReference(key);
  forgetReference('u1');
  assert.ok(rememberedReference(key), '同一個人留著');
  const late = loadReference(key);
  forgetReference('u2');
  assert.equal(rememberedReference(key), null);
  await late;
  assert.equal(rememberedReference(key), null);
  assert.equal(referenceKey(null, 'book'), '');
  assert.equal(rememberedReference(''), null);
});

test('帳戶頁和記一筆的表單同時要帳戶，只送一次請求；同一個地方再要一次就重讀', async () => {
  forgetAccounts();
  answer = named('甲');
  const start = count('/api/accounts');
  const page = readAccounts('page', 'book', 'u9');
  const form = loadReference(referenceKey('u9', 'book'));
  assert.equal(await page, (await form).accounts);
  assert.equal(count('/api/accounts') - start, 1);
  await readAccounts('page', 'book', 'u9');
  assert.equal(count('/api/accounts') - start, 2);
});

test('改過任何東西、換帳本、換人、讀取失敗之後，帳戶都不共用', async () => {
  /** 頁面先讀，中間發生一件事，表單再讀：一共送出幾次。 */
  const reads = async (between: () => unknown = () => {}, ledger = 'book', owner = 'u9') => {
    forgetAccounts();
    const start = count('/api/accounts');
    await readAccounts('page', 'book', 'u9').catch(() => {});
    await between();
    await readAccounts('form', ledger, owner).catch(() => {});
    return count('/api/accounts') - start;
  };
  assert.equal(await reads(), 1);
  assert.equal(await reads(() => apiPost('/api/transactions', {})), 2, '記一筆會改餘額');
  assert.equal(await reads(() => notifyDataChanged('transactions:offline-sync')), 2, '離線補送不經過 apiFetch');
  assert.equal(await reads(undefined, 'book2'), 2);
  assert.equal(await reads(undefined, 'book', 'u8'), 2);
  assert.equal(await reads(() => forgetReference('u8')), 2);
  answer = () => Response.json({ error: 'x' }, { status: 500 });
  assert.equal(await reads(), 2);
});

test('改帳戶之後只重讀一次：寫入時讀的那一次，跟著來的通知用同一份', async () => {
  answer = named('新名字');
  await loadReference(referenceKey('u9', 'book'), true);
  const start = count('/api/accounts');
  await apiPost('/api/accounts', { name: '新名字' });
  notifyDataChanged('accounts');
  await readAccounts('page', 'book', 'u9');
  assert.equal(count('/api/accounts') - start, 2, '一次是寫入，一次是重讀');
});
