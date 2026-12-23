// 用現行 Node 程式產生標準答案。用法：node gen.mjs <AssetPilot 路徑> <輸出資料夾>
import fs from 'node:fs';
import { twdCases } from './check-twd.mjs';
import { fifoInputs, fifoReference } from './check-fifo.mjs';
import { execFileSync } from 'node:child_process';
import path from 'node:path';
import crypto from 'node:crypto';
import { createRequire } from 'node:module';
import { fileURLToPath, pathToFileURL } from 'node:url';
const [repo, out] = process.argv.slice(2).map((p) => path.resolve(p));
if (!repo || !out) throw new Error('Usage: node gen.mjs <repo> <output>');
fs.mkdirSync(out, { recursive: true });
const require = createRequire(path.join(repo, 'package.json'));
const load = (p) => import(pathToFileURL(path.join(repo, p)).href);
const save = (n, v) => {
  if (!v.length) throw new Error(n + ' is empty');
  fs.writeFileSync(path.join(out, n + '.json'), JSON.stringify(v));
  console.log(n, v.length);
};
// 固定亂數種子，重跑會得到相同檔案（jwt 與 passkey 例外：每次用新金鑰）
let s = 20261222;
const rnd = () => {
  s = (s + 0x6d2b79f5) | 0;
  let t = Math.imul(s ^ (s >>> 15), 1 | s);
  t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
};
const int = (a, b) => a + Math.floor(rnd() * (b - a + 1));
const series = (size, fn) => Array.from({ length: size }, (_, i) => fn(i));
const bits = (f) => {
  const b = Buffer.alloc(8);
  b.writeDoubleBE(f);
  return b.toString('hex');
};

const ms = require('ms');
save(
  'duration',
  [
    '7d',
    '90d',
    '12h',
    '30m',
    '3600',
    '1.5h',
    '2 days',
    '1w',
    '1y',
    '45s',
    '500ms',
    '5 mins',
    'bad',
    '',
    '7 d ',
    '-1d',
    ...series(2000, (i) => String(i - 1000) + ['ms', 's', 'min', 'h', 'day', 'weeks', 'msec'][i % 7]),
  ].map((x) => {
    let v;
    try {
      v = x ? ms(x) : undefined;
    } catch {}
    return { in: x, ms: v ?? null };
  }),
);

const nums = [
  0, -0, 0.1, 1e21, 1e-7, 1.5e-7, 123456789012345680000, 5e-324, 1.7976931348623157e308, -2.5, 2.5,
  0.49999999999999994, 1e-6, 9.99e-7, 1e20,
];
// Exponentiation can round 10 ** 23 differently across V8 builds.
// Parsing decimal notation gives each runtime the same input bits.
for (let i = 0; i < 20000; i++) nums.push((rnd() - 0.5) * Number('1e' + int(-9, 23)));
for (let i = 0; i < 5000; i++) nums.push(int(-2000000, 2000000) / 2, int(-1e6, 1e6) / 200);
save(
  'numbers',
  nums.map((n) => ({
    bits: bits(n),
    json: JSON.stringify(n),
    round: JSON.stringify(Math.round(n)),
    round2: JSON.stringify(Math.round(n * 100) / 100),
  })),
);

const { computeTwdAmount, calcFifoLots } = await load('lib/moneyDecimal.ts');
save(
  'twd',
  Array.from({ length: 20000 }, () => {
    const a = int(0, 5e6),
      r = (rnd() * 40).toFixed(int(0, 8)),
      f = int(0, 500);
    return { a, r, f, out: computeTwdAmount(a, r, f) };
  }).concat(twdCases(computeTwdAmount)),
);
save(
  'fifo',
  Array.from({ length: 2000 }, () => {
    const txs = [];
    let held = 0;
    for (let i = 0; i < int(2, 14); i++) {
      const sell = held > 0 && rnd() < 0.45;
      const shares = sell ? int(1, held) : int(1, 3000);
      held += sell ? -shares : shares;
      txs.push({
        type: sell ? 'sell' : 'buy',
        shares,
        price: Number((rnd() * 900 + 1).toFixed(2)),
        fee: int(0, 400),
        tax: sell ? int(0, 900) : 0,
      });
    }
    return fifoReference(calcFifoLots, txs);
  }).concat(fifoInputs.map(({ scenario, txs }) => ({ scenario, ...fifoReference(calcFifoLots, txs) }))),
);

const { getNextRecurringDate } = await load('lib/recurringSchedule.ts');
const dates = ['2026-01-31', '2024-02-29', '2026-12-31', '2028-02-28', '2026-02-30', 'bad', '2026-1-1'];
for (let i = 0; i < 3000; i++)
  dates.push(new Date(Date.UTC(2020, 0, int(1, 5000))).toISOString().slice(0, 10));
save(
  'recurring-dates',
  dates.flatMap((d) =>
    ['daily', 'weekly', 'monthly', 'yearly', 'x'].map((f) => ({
      d,
      f,
      out: getNextRecurringDate(d, f),
    })),
  ),
);

const { getClientIpFromHeaders } = await load('lib/requestIp.ts');
const xffs = [
  '203.0.113.7',
  '1.1.1.1, 203.0.113.7',
  '::ffff:203.0.113.7',
  ' , 203.0.113.7 , ',
  '2001:DB8::1',
  'a,b,c',
  ...series(1000, (i) => '::ffff:192.0.2.' + (i % 255) + ', 2001:DB8::' + i.toString(16)),
];
save(
  'client-ip',
  xffs.flatMap((x) =>
    [false, true].map((trust) => {
      process.env.TRUST_PROXY = trust ? 'true' : '';
      return { xff: x, trust, out: getClientIpFromHeaders({ 'x-forwarded-for': x }) };
    }),
  ),
);

save(
  'text',
  [
    'abc',
    '記帳',
    '👨‍👩‍👧 家庭',
    'ｆｕｌｌ１２３',
    '㈱①',
    'é',
    '🇹🇼',
    ...series(2000, (i) => String.fromCodePoint(0x3000 + i) + 'e\u0301'),
  ].map((x) => ({
    in: x,
    len: x.length,
    nfkc: x.normalize('NFKC'),
  })),
);

const inputs = [
  null,
  true,
  false,
  0,
  1,
  -1.5,
  '',
  '  ',
  '12',
  ' 12 ',
  '　12',
  '1e3',
  '.5',
  '5.',
  '+7',
  '-0',
  '0x1F',
  '0b101',
  '0o17',
  '1_000',
  '1,000',
  '12px',
  'Infinity',
  '-Infinity',
  'infinity',
  'NaN',
  'null',
  'true',
  'abc',
  '0',
  '00012',
  '1e400',
  '0x',
  '--1',
  '９',
  ...series(
    2000,
    (i) =>
      ['  ' + i + ' ', '0x' + i.toString(16), String(-i) + '.5', '1e-' + (i % 350), i + 'abc'][i % 5],
  ),
];
save(
  'coerce',
  inputs.map((v) => ({
    in: v,
    number: Number.isNaN(Number(v)) ? 'NaN' : String(Number(v)),
    string: String(v || ''),
    truthy: Boolean(v),
  })),
);

const jwt = require('jsonwebtoken');
const sec = 'golden-only-secret-not-real',
  ring = Buffer.alloc(32, 7);
const p = { userId: 'u1', tokenVersion: 3, sessionId: 's1' };
const observed = Math.floor(Date.now() / 1000);
const now = observed + 60;
// nosemgrep: javascript.jsonwebtoken.security.jwt-hardcode.hardcoded-jwt-secret -- 測試用假金鑰
const valid = jwt.sign(p, sec, { algorithm: 'HS256' });
const split = valid.lastIndexOf('.') + 1;
const tampered = valid.slice(0, split) + (valid[split] === 'A' ? 'B' : 'A') + valid.slice(split + 1);
save(
  'jwt',
  [
    // nosemgrep: javascript.jsonwebtoken.security.jwt-hardcode.hardcoded-jwt-secret -- 測試用假金鑰
    { name: 'legacy', token: jwt.sign(p, sec, { expiresIn: '7d', algorithm: 'HS256' }), ok: true },
    {
      name: 'kid',
      // nosemgrep: javascript.jsonwebtoken.security.jwt-hardcode.hardcoded-jwt-secret -- 測試用假金鑰
      token: jwt.sign(p, ring, { expiresIn: '90d', algorithm: 'HS256', keyid: 'k_test' }),
      ok: true,
    },
    // nosemgrep: javascript.jsonwebtoken.security.jwt-hardcode.hardcoded-jwt-secret -- 測試用假金鑰
    { name: 'expired', token: jwt.sign(p, sec, { expiresIn: -10, algorithm: 'HS256' }), ok: false },
    // nosemgrep: javascript.jsonwebtoken.security.jwt-hardcode.hardcoded-jwt-secret -- 測試用假金鑰
    { name: 'hs512', token: jwt.sign(p, sec, { algorithm: 'HS512' }), ok: false },
    // nosemgrep: javascript.jsonwebtoken.security.jwt-hardcode.hardcoded-jwt-secret -- 測試用假金鑰
    { name: 'none', token: jwt.sign(p, null, { algorithm: 'none' }), ok: false },
    {
      name: 'unknown-kid',
      // nosemgrep: javascript.jsonwebtoken.security.jwt-hardcode.hardcoded-jwt-secret -- 測試用假金鑰
      token: jwt.sign(p, sec, { algorithm: 'HS256', keyid: 'k_missing' }),
      ok: false,
    },
    { name: 'tampered', token: tampered, ok: false },
    ...series(2000, (i) => {
      // nosemgrep: javascript.jsonwebtoken.security.jwt-hardcode.hardcoded-jwt-secret -- 測試用假金鑰
      const token = jwt.sign({ ...p, iat: observed }, sec, { expiresIn: i - 940, algorithm: 'HS256' });
      let ok = true;
      try {
        // nosemgrep: javascript.jsonwebtoken.security.jwt-hardcode.hardcoded-jwt-secret -- 測試用假金鑰
        jwt.verify(token, sec, { algorithms: ['HS256'], clockTimestamp: now });
      } catch {
        ok = false;
      }
      return { name: 'expiry ' + (i - 1000), token, ok };
    }),
  ].map((c) => ({ ...c, now })),
);

const { server } = await import(
  pathToFileURL(path.join(repo, 'node_modules/@passwordless-id/webauthn/dist/esm/index.js')).href
);
const b64 = (b) => Buffer.from(b).toString('base64url');
const sha = (b) => crypto.createHash('sha256').update(b).digest();
const cases = [];
for (const alg of ['ES256', 'RS256']) {
  const { publicKey, privateKey } =
    alg === 'ES256'
      ? crypto.generateKeyPairSync('ec', { namedCurve: 'P-256' })
      : crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
  const mk = async (name, o = {}) => {
    const cd = {
      type: 'webauthn.get',
      challenge: 'chal-1',
      origin: 'https://asset.example.com',
      crossOrigin: false,
      ...o.cd,
    };
    const auth = Buffer.concat([
      sha(o.rp ?? 'asset.example.com'),
      Buffer.from([o.flags ?? 5]),
      Buffer.from(new Uint8Array(new Uint32Array([o.count ?? 9]).buffer)).reverse(),
    ]);
    const cdj = Buffer.from(JSON.stringify(cd));
    let sig = crypto.sign('sha256', Buffer.concat([auth, sha(cdj)]), privateKey);
    if (o.badSig) sig = Buffer.from(sig.map((x, i) => (i === sig.length - 1 ? x ^ 1 : x)));
    const a = {
      id: o.id ?? 'cred-1',
      response: { authenticatorData: b64(auth), clientDataJSON: b64(cdj), signature: b64(sig) },
    };
    const c = {
      id: 'cred-1',
      publicKey: b64(publicKey.export({ type: 'spki', format: 'der' })),
      algorithm: alg,
      transports: [],
    };
    let ok = true,
      counter = 0;
    try {
      counter = (
        await server.verifyAuthentication(a, c, {
          challenge: 'chal-1',
          origin: 'https://asset.example.com',
          userVerified: true,
          counter: o.stored ?? 0,
        })
      ).counter;
    } catch {
      ok = false;
    }
    cases.push({
      name: alg + ' ' + name,
      assertion: a,
      publicKey: c.publicKey,
      algorithm: alg,
      stored: o.stored ?? 0,
      ok,
      counter,
    });
  };
  for (let i = 0; i < 1000; i++) await mk('valid ' + i, { count: i + 1 });
  await mk('counter 0/0', { count: 0 });
  await mk('counter same', { count: 9, stored: 9 });
  await mk('counter back', { count: 3, stored: 9 });
  await mk('counter reset to 0', { count: 0, stored: 9 });
  await mk('counter up', { count: 10, stored: 9 });
  await mk('no UV', { flags: 1 });
  await mk('no UP', { flags: 4 });
  await mk('backup flags', { flags: 0x1d });
  await mk('bad sig', { badSig: true });
  await mk('wrong id', { id: 'x' });
  await mk('wrong challenge', { cd: { challenge: 'z' } });
  await mk('wrong origin', { cd: { origin: 'https://evil.example' } });
  await mk('wrong type', { cd: { type: 'webauthn.create' } });
  await mk('crossOrigin', { cd: { crossOrigin: true } });
  await mk('wrong rp', { rp: 'evil.example' });
}
save('passkey', cases);

// Load the TypeScript import hooks only in a child with synthetic settings.
// Do not inherit deployment secrets or any database URL from the shell.
for (const script of ['./extended.mjs', './foundation.mjs']) {
  execFileSync(
    process.execPath,
    [
      '--experimental-transform-types',
      '--import',
      pathToFileURL(path.join(repo, 'tests/setup/register.mjs')).href,
      fileURLToPath(new URL(script, import.meta.url)),
      repo,
      out,
    ],
    { stdio: 'inherit', env: { NODE_ENV: 'test', TZ: 'UTC', LANG: 'en_US.UTF-8' } },
  );
}
