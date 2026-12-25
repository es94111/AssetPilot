import assert from 'node:assert/strict';
import { test } from 'node:test';
import { isUnsure, readReply } from '../../components/features/data-transfer/reply';

const failure = async (res: Response) => { try { await readReply(res); } catch (error) { return error; } throw new Error('應該要失敗'); };
const json = (status: number, body: object) => Response.json(body, { status });

test('伺服器自己說失敗才是失敗，逾時和看不懂的回應都是不確定', async () => {
  assert.equal(isUnsure(await failure(json(500, { error: '無法完成', code: 'backup_failed' }))), false);
  assert.equal(isUnsure(await failure(json(422, { error: 'RESTORE_FAILED_ROLLED_BACK' }))), false);
  assert.equal(isUnsure(await failure(json(503, { error: 'database_read_only' }))), false);
  assert.equal(isUnsure(await failure(json(504, { error: 'timeout' }))), true);
  assert.equal(isUnsure(await failure(json(502, { error: 'bad gateway' }))), true);
  assert.equal(isUnsure(await failure(new Response('<html>', { status: 504 }))), true);
  assert.equal(isUnsure(await failure(new Response('<html>', { status: 500 }))), true);
  assert.equal(isUnsure(await failure(new Response('<html>登入 Wi-Fi</html>', { status: 200 }))), true);
  assert.equal(isUnsure(await failure(new Response('<html>', { status: 413 }))), false);
  assert.equal(isUnsure(new TypeError('Failed to fetch')), true);
  assert.deepEqual(await readReply(json(200, { ok: true })), { ok: true });
});
