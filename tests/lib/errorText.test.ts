// tests/lib/errorText.test.ts — 畫面顯示看得懂的錯誤說明，程式用代碼判斷原因
import assert from 'node:assert/strict';
import test from 'node:test';
import { ApiResponseError, apiFetch, errorText } from '../../lib/clientApi.ts';

/** 伺服器回 body 時，畫面拿到的錯誤。 */
async function failure(status: number, body: unknown): Promise<ApiResponseError> {
  const original = globalThis.fetch;
  globalThis.fetch = (async () => Response.json(body, { status })) as typeof fetch;
  try {
    await apiFetch('/api/x', { skipActiveLedger: true });
  } catch (error) {
    assert.ok(error instanceof ApiResponseError);
    return error;
  } finally {
    globalThis.fetch = original;
  }
  throw new Error('沒有錯誤');
}

test('message 和 error 顯示有中文的那一個', async () => {
  assert.equal((await failure(409, { error: 'OptimisticLockConflict', message: '此筆已被其他裝置修改' })).message, '此筆已被其他裝置修改');
  assert.equal((await failure(500, { error: '對帳匯入失敗，已整批回滾', message: 'Invalid time value' })).message, '對帳匯入失敗，已整批回滾');
  assert.equal((await failure(400, { error: '日期格式無效' })).message, '日期格式無效');
});

test('只有代碼時說明下一步，並保留代碼給程式判斷', async () => {
  const error = await failure(400, { error: 'last_admin_protected' });
  assert.equal(error.code, 'last_admin_protected');
  assert.equal(error.message, '操作失敗，請重新整理後再試（last_admin_protected）');
  assert.equal((await failure(422, { error: '沒有欠款', code: 'NoPayableCards' })).code, 'NoPayableCards');
  assert.equal(errorText({}, 502, '登入失敗'), '登入失敗（HTTP 502）');
});
