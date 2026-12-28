import assert from 'node:assert/strict';
import test from 'node:test';
import { appleCallbackProblem } from '../../lib/loginProblem.ts';
import { appleAuthorizeURL } from '../../lib/appleWebLogin.ts';

test('Apple 授權只允許官方 HTTPS 登入頁', () => {
  const valid = 'https://appleid.apple.com/auth/authorize?state=demo';
  assert.equal(appleAuthorizeURL(valid), valid);
  for (const url of [
    'http://appleid.apple.com/auth/authorize',
    'https://appleid.apple.com.example.invalid/auth/authorize',
    'https://example.invalid/auth/authorize',
    'https://example.invalid@appleid.apple.com/auth/authorize',
    'https://appleid.apple.com/other',
    '/auth/authorize',
    undefined,
  ]) assert.throws(() => appleAuthorizeURL(url));
});

test('Apple Web 回跳只將已知原因顯示為站內訊息', () => {
  assert.deepEqual(appleCallbackProblem('link_required'), { name: 'appleLinkRequired' });
  assert.deepEqual(appleCallbackProblem('wrong_account'), { name: 'appleWrongAccount' });
  assert.deepEqual(appleCallbackProblem('registration_unavailable'), { name: 'appleRegistrationUnavailable' });
  assert.deepEqual(appleCallbackProblem('cancelled'), { name: 'appleCancelled' });
  assert.deepEqual(appleCallbackProblem('不能直接顯示的資料'), { name: 'apple' });
});
