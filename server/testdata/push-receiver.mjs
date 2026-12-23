// 由 internal/push 的測試呼叫：用 web-push 相依的套件解開 Go 送出的訊息，並驗證 VAPID 簽章。
// 標準輸入是 JSON 陣列，標準輸出是每一則的明文、簽章內容，以及用錯誤密鑰是否仍解得開。
import crypto from 'node:crypto';
import { createRequire } from 'node:module';
import { json } from 'node:stream/consumers';

const require = createRequire(createRequire(import.meta.url).resolve('web-push'));
const ece = require('http_ece');
const jws = require('jws');

const open = ({ body, privateKey, auth }) => {
  const curve = crypto.createECDH('prime256v1');
  curve.setPrivateKey(privateKey, 'base64url');
  return ece.decrypt(Buffer.from(body, 'base64'), { version: 'aes128gcm', privateKey: curve, authSecret: auth }).toString('utf8');
};

const out = (await json(process.stdin)).map((message) => {
  const [, token, key] = /^vapid t=([^,]+), k=([A-Za-z0-9_-]+)$/.exec(message.authorization);
  const point = Buffer.from(key, 'base64url');
  const pem = crypto.createPublicKey({ format: 'jwk', key: {
    kty: 'EC', crv: 'P-256', x: point.subarray(1, 33).toString('base64url'), y: point.subarray(33).toString('base64url'),
  } }).export({ type: 'spki', format: 'pem' });
  let leaked = true;
  try {
    open({ ...message, auth: crypto.randomBytes(16).toString('base64url') });
  } catch {
    leaked = false;
  }
  return { plain: open(message), key, verified: jws.verify(token, 'ES256', pem), header: jws.decode(token).header, claims: jws.decode(token).payload, leaked };
});
process.stdout.write(JSON.stringify(out));
