// 推播：訂閱內容的檢查、聯絡網址、通知內容，以及 web-push 加密後的訊息。
import crypto from 'node:crypto';
import { createRequire } from 'node:module';
import { cross, int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const core = await lib('webPushCore');
const { getVapidSubject } = await lib('webPushConfig');
const { createTranslator } = await lib('i18n/translate');
const { zhTW } = await lib('i18n/dictionaries/zh-TW');
const text = (n, chars) => series(n, () => pick([...chars])).join('');
const url64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';

const hosts = ['fcm.googleapis.com', 'FCM.GoogleApis.com', 'android.googleapis.com', 'updates.push.services.mozilla.com', 'push.services.mozilla.com',
  'web.push.apple.com', 'api.push.apple.com', 'push.apple.com', 'wns2-a.notify.windows.com', 'notify.windows.com', 'fcm.googleapis.com.', 'fcm%2egoogleapis.com',
  'evilfcm.googleapis.com', 'fcm.googleapis.com.evil.test', 'x.push.apple.com.evil.test', 'localhost', '127.0.0.1', '[::1]', '', 'a b', 'evil.test'];
// nosemgrep: javascript.lang.security.detect-insecure-websocket.detect-insecure-websocket -- 測試資料，確認這種網址會被拒絕
const schemes = ['https://', 'HTTPS://', 'https:', 'https:/', 'https:\\\\', 'https:////', ' https://', '\nhttps://', 'ht\ttps://', 'http://', 'ws://', 'ftp://', 'foo:', 'mailto:', '//', '', '1:'];
const users = ['', '', '', '', '@', ':@', 'user@', 'user:pass@', ':pass@', 'fcm.googleapis.com@'];
const ports = ['', '', '', '', ':', ':443', ':0443', ':8443', ':80', ':0', ':65536', ':x'];
const paths = ['', '/', '/fcm/send/abc:APA91', '/w/?token=a%2Fb', '?q=1', '#x', '\\a', '/a#b?c', '/@fcm.googleapis.com', '/' + 'x'.repeat(2010), '/' + 'x'.repeat(2040), '/\u{1F600}', ' '];
const endpoint = () => (rnd() < 0.55 ? 'https://' : pick(schemes)) + pick(users) + (rnd() < 0.5 ? hosts[0] : pick(hosts)) + pick(ports) + pick(paths);
const good = () => ({ endpoint: 'https://fcm.googleapis.com/fcm/send/' + text(8, url64), keys: { p256dh: text(87, url64), auth: text(22, url64) } });
const keyLike = (lengths) => pick([() => text(pick(lengths), url64), () => text(pick(lengths), url64 + '+/'), () => text(pick(lengths) - 1, url64) + '=', () => ` ${text(pick(lengths), url64)}\n`, () => '', () => null, () => 5, () => undefined])();
const p256dh = () => keyLike([79, 80, 87, 88, 128, 129]);
const auth = () => keyLike([19, 20, 22, 25, 32, 33]);
const bodies = [
  () => ({ ...good(), endpoint: endpoint() }), () => ({ ...good(), endpoint: endpoint() }), () => ({ ...good(), endpoint: endpoint() }),
  () => ({ ...good(), keys: { p256dh: p256dh(), auth: text(22, url64) } }), () => ({ ...good(), keys: { p256dh: text(87, url64), auth: auth() } }),
  () => ({ endpoint: good().endpoint, p256dh: p256dh(), auth: auth() }), () => ({ ...good(), keys: { auth: auth() }, p256dh: text(87, url64) }),
  () => ({ ...good(), keys: pick([null, 'x', 1, [], undefined]) }), () => ({ ...good(), endpoint: pick([null, 1, true, {}, '', '  ']) }),
];
const wraps = [(b) => b, (b) => ({ subscription: b }), (b) => ({ ...b, subscription: null }), (b) => ({ ...b, subscription: pick(['x', 0, '', false, 5, true, [], [1]]) })];
save('push-subscription', series(6000, () => {
  const body = JSON.stringify((rnd() < 0.7 ? wraps[1] : pick(wraps))(pick(bodies)()));
  const parsed = JSON.parse(body);
  try {
    const out = core.normalizePushSubscription(parsed.subscription ?? parsed);
    return { body, ...out, host: core.endpointHost(out.endpoint) };
  } catch (error) {
    return { body, error: error.message };
  }
}));

const appUrls = ['', 'https://asset.example.com', 'https://asset.example.com/', 'https://asset.example.com/app', 'https://asset.example.com:8443', 'HTTPS://Asset.Example.com', 'http://localhost:3000', 'http://asset.example.com', 'asset.example.com', 'https://u@asset.example.com', ' '];
const mails = ['', ' ', 'me@example.com', ' me@example.com ', 'nobody', 'AssetPilot <me@example.com>'];
save('push-subject', cross(appUrls, mails, mails, ['', 'host-1', '主機'], ['', 'postgresql://u:p@db/x']).map(([APP_URL, ADMIN_EMAIL, EMAIL_FROM, HOSTNAME, DATABASE_URL]) => {
  const env = { APP_URL, ADMIN_EMAIL, EMAIL_FROM, HOSTNAME, DATABASE_URL };
  Object.assign(process.env, env);
  return { env, out: getVapidSubject() };
}));

const t = createTranslator(zhTW);
const id = () => pick([crypto.createHash('sha256').update(String(rnd())).digest('hex').slice(0, 32), 'acc:1', '帳戶', '']);
save('push-event', series(2000, () => {
  const [ref, date] = [id(), `20${int(10, 99)}-${String(int(1, 12)).padStart(2, '0')}-${String(int(1, 28)).padStart(2, '0')}`];
  const category = pick(core.PUSH_CATEGORIES);
  const event = {
    bill_due: { accountId: ref, cycleEnd: date }, dividend: { dividendId: ref }, budget_exceeded: { budgetId: ref, yearMonth: date.slice(0, 7) },
  }[category];
  return { category, ref, date, key: core.eventKeyOf({ category, ...event }), payload: core.serializePushPayload(core.buildPushPayload({ category, ...event }, t)) };
}));

// 加密每次都用新的金鑰和隨機值，所以只核對輸入和錯誤文字。Go 解得開 Node 的訊息，
// 才能證明 Go 測試裡的解密方式正確，再用它檢查 Go 自己加密的訊息。
const webpush = createRequire(import.meta.url)('web-push');
const receivers = series(40, () => {
  const key = crypto.createECDH('prime256v1');
  key.generateKeys();
  const secret = key.getPrivateKey(); // 開頭是 0 時會少一個位元組，要補在最前面
  return { $public: key.getPublicKey('base64url'), $private: Buffer.concat([Buffer.alloc(32 - secret.length), secret]).toString('base64url') };
});
const offCurve = ['B'.repeat(87), 'C'.repeat(87), 'A'.repeat(87), 'B'.repeat(88), 'B'.repeat(86), 'B'.repeat(86) + '==', 'unused'];
save('push-encryption', series(2000, (i) => {
  const secret = text(pick([20, 21, 22, 22, 22, 22, 23, 24, 25, 29, 32]), url64);
  const plain = pick(['{"title":"AssetPilot 通知"}', 'x', 'x'.repeat(int(1, 3000)), '測試🌕']);
  const bad = i % 10 === 0 ? pick(offCurve) : '';
  const receiver = receivers[i % receivers.length];
  try {
    const { cipherText } = (webpush.default ?? webpush).encrypt(bad || receiver.$public, secret, plain, 'aes128gcm');
    return { bad, secret, plain, ...receiver, $message: cipherText.toString('base64'), size: cipherText.length };
  } catch (error) {
    return { bad, secret, plain, ...receiver, error: error.message };
  }
}));
