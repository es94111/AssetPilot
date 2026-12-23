// Passkey 驗證失敗的錯誤文字、復原碼與首次設定的輸入檢查。
import crypto from 'node:crypto';
import { int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

process.env.JWT_SECRET = 'login-cases-secret-not-real';
delete process.env.RECOVERY_CODE_LEGACY_PEPPER;

const origin = 'https://asset.example.com';
process.env.ALLOWED_ORIGINS = origin;
const { verifyPasskeyRegistration } = await lib('passkeyRegistration');
const { server } = await import('@passwordless-id/webauthn');

const sha = (v) => crypto.createHash('sha256').update(v).digest();
const b64 = (v) => Buffer.from(v).toString('base64url');
const pairs = [
  ['ES256', -7, crypto.generateKeyPairSync('ec', { namedCurve: 'P-256' })],
  ['RS256', -257, crypto.generateKeyPairSync('rsa', { modulusLength: 2048 })],
  ['EdDSA', -8, crypto.generateKeyPairSync('ed25519')],
].map(([name, code, pair]) => ({ name, code, key: pair.privateKey, spki: b64(pair.publicKey.export({ type: 'spki', format: 'der' })) }));
const outcome = async (fn) => {
  try {
    return { ok: true, out: await fn() };
  } catch (e) {
    return { ok: false, error: e.message };
  }
};
// 好幾處同時不符時，先回報哪一個也要相同。
const client = (type, challenge) => ({
  type: rnd() < 0.15 ? pick(['webauthn.get', 'webauthn.create', '', 'payment.get']) : type,
  challenge: rnd() < 0.15 ? pick(['other', '', '中文']) : challenge,
  origin: rnd() < 0.15 ? pick(['https://other.example.com', 'http://asset.example.com', 'https://asset.example.com:8443', 'nonsense']) : origin,
  ...(rnd() < 0.15 ? pick([{ crossOrigin: true }, { crossOrigin: true, topOrigin: 'https://top.example.com' }]) : { crossOrigin: false }),
});
const rpHash = () => sha(rnd() < 0.15 ? 'other.example.com' : 'asset.example.com');

const registrations = [];
for (let i = 0; i < 2000; i++) {
  const [device, challenge, id] = [pick(pairs), 'challenge-' + i, sha('credential-' + i)];
  const head = Buffer.alloc(23);
  head[0] = rnd() < 0.15 ? 65 : 69;
  head.writeUInt16BE(32, 21);
  const auth = Buffer.concat([rpHash(), head, id]);
  const registration = {
    id: b64(id),
    response: {
      clientDataJSON: b64(JSON.stringify(client('webauthn.create', challenge))),
      authenticatorData: b64(auth), publicKey: device.spki,
      publicKeyAlgorithm: rnd() < 0.15 ? pick([0, 7, -37]) : device.code, transports: ['internal', 'hybrid'],
    },
  };
  const broken = i % 50;
  if (broken === 0) registration.response = undefined;
  if (broken === 1) registration.response.clientDataJSON = '';
  if (broken === 2) registration.response.clientDataJSON = '!!';
  if (broken === 3) registration.response.clientDataJSON = 'A';
  if (broken === 4) registration.response.authenticatorData = b64(auth.subarray(0, 20));
  const result = await outcome(async () => (await verifyPasskeyRegistration(registration, challenge, origin)).algorithm);
  registrations.push({ challenge, $registration: registration, ok: result.ok, error: result.error ?? '' });
}
save('passkey-register-errors', registrations);

const assertions = [];
for (let i = 0; i < 2000; i++) {
  const [device, challenge, stored, count] = [pick(pairs), 'challenge-' + i, pick([0, 0, 5]), int(0, 9)];
  const tail = Buffer.alloc(5);
  tail[0] = rnd() < 0.2 ? pick([0, 1, 4]) : 5;
  tail.writeUInt32BE(count, 1);
  const auth = Buffer.concat([rpHash(), tail]);
  const cdj = Buffer.from(JSON.stringify(client('webauthn.get', challenge)));
  const signature = crypto.sign(device.name === 'EdDSA' ? null : 'sha256', Buffer.concat([auth, sha(cdj)]), device.key);
  if (rnd() < 0.05) signature[signature.length - 1] ^= 1;
  const assertion = {
    id: rnd() < 0.05 ? 'other' : 'cred-1',
    response: { authenticatorData: b64(auth), clientDataJSON: b64(cdj), signature: b64(signature) },
  };
  if (i % 50 === 0) assertion.response = undefined;
  if (i % 50 === 1) assertion.response.signature = '!!';
  const result = await outcome(async () => (await server.verifyAuthentication(assertion,
    { id: 'cred-1', publicKey: device.spki, algorithm: device.name, transports: [] },
    { challenge, origin, userVerified: true, counter: stored })).counter);
  assertions.push({ challenge, algorithm: device.name, stored, ok: result.ok, counter: result.out ?? 0, $publicKey: device.spki, $assertion: assertion, $error: result.error ?? '' });
}
save('passkey-login-errors', assertions);

const recovery = await lib('accountRecovery');
const pieces = [...'0123456789ABCDEFGHJKMNPQRSTVWXYZabcdefghijklmnopqrstuvwxyz -_.', 'ß', 'ı', 'ﬁ', 'é', '０', '中', '🌕', 'ŉ'];
save('recovery-code', series(2500, (i) => {
  const input = i < 8 ? ['', null, 0, 12345678, true, false, 1.5, '    '][i] : series(int(1, 45), () => pick(pieces)).join('');
  const normalized = recovery.normalizeRecoveryCode(input);
  const hash = recovery.hashRecoveryCode(normalized);
  const legacy = crypto.createHmac('sha256', process.env.JWT_SECRET).update('recovery-code:' + normalized).digest('hex');
  const stored = pick([hash, legacy, hash.toUpperCase(), '', 'zz', hash.slice(2)]);
  const version = pick([1, 2, 2, 3]);
  return { input, normalized, hash, stored, version, match: recovery.verifyRecoveryCodeHash(normalized, stored, version) };
}));

const setup = await lib('setupBootstrap');
const emails = ['admin@example.com', ' Admin@Example.COM ', 'nope', 'a@b', 'a@b.co', 'a..b@c.co', '@c.co', 'a@@c.co', '', null, 5, 'İ@x.tw', 'x'.repeat(250) + '@a.tw'];
const names = ['Root', '  管理員  ', '', '   ', null, 7, false, '名'.repeat(61), 'a'.repeat(59) + '  b', '\u3000全形\ufeff'];
save('setup-input', series(2000, (i) => {
  const [email, displayName, token] = [emails[i % emails.length], pick(names), series(int(1, 60), () => pick([...'abcXYZ019-_中'])).join('')];
  const row = { email, displayName, token, hash: setup.hashSetupToken(token), out: null, error: '' };
  try {
    row.out = setup.validateSetupIdentity({ email, displayName });
  } catch (e) {
    row.error = e.message;
  }
  return row;
}));
