// 登入失敗時要講對原因。伺服器的錯誤沒有代碼，這裡同時確認比對用的文字還在 Go 的程式裡。
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { zhTW } from '../../lib/i18n/dictionaries/zh-TW.ts';
import { GoogleCodeError, googleProblem, LoginResponseError, passkeyBlocker, passkeyProblem, PROBLEMS, readReply, SERVER_TEXTS } from '../../lib/loginProblem.ts';

const browserError = (name: string) => Object.assign(new Error('English text'), { name });

test('every problem has a title and a next step', () => {
  const texts = (zhTW as any).ui.entry.problem;
  assert.deepEqual(Object.keys(texts).sort(), [...PROBLEMS].sort());
  for (const name of PROBLEMS) assert.ok(texts[name].title && texts[name].hint, name);
});

test('the server still uses the texts that are matched here', () => {
  const source = ['auth', 'login', 'oauthlogin', 'httpapi'].flatMap((name) => {
    const folder = path.join('server/internal', name);
    return readdirSync(folder).filter((file) => file.endsWith('.go') && !file.endsWith('_test.go')).map((file) => readFileSync(path.join(folder, file), 'utf8'));
  }).join('\n');
  for (const [text] of SERVER_TEXTS) assert.ok(source.includes(text), `伺服器已經沒有「${text}」`);
});

test('server replies are explained by cause', () => {
  const google = (status: number, message: string) => googleProblem(new LoginResponseError(status, message));
  assert.deepEqual(google(403, '此 Email 未被管理員允許註冊'), { name: 'emailNotAllowed' });
  assert.deepEqual(google(403, '目前已關閉第三方服務註冊，請聯絡管理員開放第三方登入'), { name: 'registrationClosed' });
  assert.deepEqual(google(403, '帳號已停用，請聯繫管理員'), { name: 'disabled' });
  assert.deepEqual(google(403, '這個信箱的帳號已連結另一個 Google 帳號，請用原本的 Google 帳號或 Passkey 登入，再到「帳號設定」更換。'), { name: 'otherGoogle' });
  assert.deepEqual(google(400, 'state_mismatch'), { name: 'googleExpired' });
  assert.deepEqual(google(403, '真人驗證服務暫時無法使用，請稍後再試'), { name: 'humanDown' });
  assert.deepEqual(google(403, '請先完成真人驗證'), { name: 'human' });
  assert.deepEqual(google(429, '登入嘗試次數過多，請 15 分鐘後再試'), { name: 'tooMany' });
  assert.deepEqual(passkeyProblem(new LoginResponseError(401, '找不到對應的 Passkey 憑證')), { name: 'passkeyUnknown' });
  assert.deepEqual(passkeyProblem(new LoginResponseError(401, 'Passkey 驗證失敗：bad signature')), { name: 'passkeyRejected' });
});

test('unknown replies keep the Chinese explanation and hide English codes', () => {
  assert.deepEqual(passkeyProblem(new LoginResponseError(503, '資料庫連線暫時不可用，請稍後再試')), { name: 'server', title: '資料庫連線暫時不可用，請稍後再試' });
  assert.deepEqual(googleProblem(new LoginResponseError(400, 'some_new_code')), { name: 'google' });
  assert.deepEqual(googleProblem(new LoginResponseError(502, '')), { name: 'server' });
});

test('cancelling, timing out and an unusable address are told apart', () => {
  assert.equal(passkeyProblem(browserError('NotAllowedError'), 3_000).name, 'passkeyCancelled');
  assert.equal(passkeyProblem(browserError('NotAllowedError'), 60_000).name, 'passkeyTimeout');
  assert.equal(passkeyProblem(browserError('SecurityError')).name, 'address');
  assert.equal(passkeyProblem(new TypeError('Failed to fetch')).name, 'network');
  assert.equal(googleProblem(new TypeError('Failed to fetch')).name, 'network');
  assert.equal(googleProblem(new GoogleCodeError('cancelled', '')).name, 'googleCancelled');
  assert.equal(googleProblem(new GoogleCodeError('popup', '')).name, 'googlePopup');
});

test('a page without https is not blamed on the browser', () => {
  assert.equal(passkeyBlocker({ isSecureContext: true, PublicKeyCredential: class {} }), null);
  assert.equal(passkeyBlocker({ isSecureContext: true })?.name, 'unsupported');
  assert.equal(passkeyBlocker({ isSecureContext: false })?.name, 'insecure');
});

test('a success status without JSON is not a success', async () => {
  await assert.rejects(readReply(new Response('<html>Wi-Fi 登入</html>', { status: 200 })), (error) => error instanceof LoginResponseError && error.status === 502);
  assert.deepEqual(await readReply(new Response('{"ok":true}')), { ok: true });
});
