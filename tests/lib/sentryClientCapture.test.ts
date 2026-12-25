import assert from 'node:assert/strict';
import test from 'node:test';

// 狀態留在模組裡，每個測試各自載入一份。
let copy = 0;
const load = () => import(`../../lib/sentryClientCapture.ts?${++copy}`) as Promise<typeof import('../../lib/sentryClientCapture.ts')>;

test('還沒準備好時的錯誤先留著，準備好就照順序送出，之後直接送', async () => {
  const { captureClientException, markSentryClientReady } = await load();
  const sent: unknown[] = [];
  captureClientException('甲');
  captureClientException('乙');
  markSentryClientReady((error) => sent.push(error));
  captureClientException('丙');
  assert.deepEqual(sent, ['甲', '乙', '丙']);
});

test('一直沒準備好時最多留 20 個', async () => {
  const { captureClientException, markSentryClientReady } = await load();
  const sent: unknown[] = [];
  for (let i = 0; i < 50; i++) captureClientException(i);
  markSentryClientReady((error) => sent.push(error));
  assert.equal(sent.length, 20);
});

test('網站沒有啟用時全部丟掉', async () => {
  const { captureClientException, markSentryClientDisabled, markSentryClientReady } = await load();
  const sent: unknown[] = [];
  captureClientException('甲');
  markSentryClientDisabled();
  captureClientException('乙');
  markSentryClientReady((error) => sent.push(error));
  assert.deepEqual(sent, []);
});
