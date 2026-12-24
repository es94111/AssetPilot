// 物件儲存與照片格式：設定讀取、端點檢查、S3 簽章與錯誤文字、點陣圖辨識。
// 網域查詢和 fetch 都換成替身，不會連線。
import dns from 'node:dns/promises';
import { syncBuiltinESMExports } from 'node:module';
import { attempt, int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

let answers = [];
dns.lookup = async () => {
  if (!answers.length) throw new Error('ENOTFOUND');
  return answers.map((address) => ({ address, family: address.includes(':') ? 6 : 4 }));
};
syncBuiltinESMExports();
const s3 = await lib('s3Storage');
const mega = await lib('megaS4');
const { detectRasterImageMime } = await lib('transactionAttachments');

const later = async (fn) => {
  try {
    return { out: (await fn()) ?? null };
  } catch (e) {
    return { error: e.message, ...(e instanceof s3.S3ObjectReadError ? { read: e.status } : {}) };
  }
};
const maybe = (list) => rnd() < 0.3 ? undefined : pick(list);

const hosts = ['', ' ', 's3.example.com', 'https://s3.example.com/', 'http://s3.example.com//', ' https://s3.example.com/base/ ', 'HTTPS://S3.example.com', 'https://s3.eu-central-1.s4.mega.io'];
const prefixes = ['', ' ', '/', 'a/b', '//a///b//', ' /assetpilot/ ', '照片', '\ufeffx/'];
const regions = ['', 'eu-central-1', ' ca-west-1 ', 'us-east-1', 'EU-CENTRAL-1'];
const names = ['a.apb', '備份 1.apb', '🌕.apb', 'a/b\\c', '', '..', "a'b(c)*!~"];
save('s3-config', series(3000, () => {
  const envPrefix = pick(['S3', 'MEGA_S4', 'TRANSACTION_PHOTO_S3']);
  const env = {};
  for (const [name, list] of Object.entries({
    ACCESS_KEY_ID: ['', ' ', 'key', ' key '], SECRET_ACCESS_KEY: ['', 'secret', ' secret\n'],
    BUCKET: ['', ' ', 'photos', ' photos '], REGION: regions, ENDPOINT: hosts, PREFIX: prefixes,
  })) {
    const value = maybe(list);
    if (value !== undefined) env[envPrefix + '_' + name] = value;
  }
  const defaults = {};
  for (const [name, list] of Object.entries({ endpoint: hosts, region: regions, bucket: ['', 'fallback'], prefix: prefixes })) {
    const value = maybe(list);
    if (value !== undefined) defaults[name] = value;
  }
  Object.assign(process.env, env);
  const [prefix, key] = [pick(prefixes), pick([...prefixes, ...names])];
  const row = {
    env, envPrefix, defaults, prefix, key, status: s3.getS3ConfigStatus(envPrefix, defaults),
    config: attempt(() => s3.getS3Config(envPrefix, defaults)), mega: mega.getMegaS4ConfigStatus(), joined: s3.joinS3Key(prefix, key),
  };
  for (const name of Object.keys(env)) delete process.env[name];
  return row;
}));

const megaHosts = ['https://s3.eu-central-1.megas4.com', 'https://s3.eu-central-1.s4.mega.io/', 'HTTPS://S3.X.S4.MEGA.IO', 'http://s3.a.s4.mega.io', 'https://s3.a.b.s4.mega.io',
  'https://s3.a.s4.mega.io.example.com', 'https://s3.a.s4.mega.io//', 'https://s3..megas4.com', 'https://\u017f3.a.megas4.com', 'https://s3.a.megas4.com\n', ' https://s3.a.megas4.com', ''];
const octet = () => pick([0, 1, 2, 10, 15, 16, 18, 19, 31, 32, 63, 64, 99, 100, 101, 127, 128, 168, 169, 172, 192, 198, 223, 224, 240, 254, 255, int(0, 255)]);
const v4 = () => pick([[10, 1], [172, int(14, 33)], [192, 168], [169, 254], [100, int(62, 129)], [198, int(17, 20)], [192, 0], [8, 8], [octet(), octet()]]).concat(octet(), octet()).join('.');
const v6 = () => pick(['::1', '::', 'fe80::1', 'febf::1', 'fec0::1', 'fc00::1', 'fdff::2', 'ff02::1', '64:ff9b::a00:1', '64:ff9b:1::1', '2001:db8::1', '2606:4700::1111', '::ffff:' + v4(), 'fe7f::1', 'fb00::1', '1::']);
const literal = () => {
  const ip = v4().split('.').map(Number);
  const n = ((ip[0] << 24) | (ip[1] << 16) | (ip[2] << 8) | ip[3]) >>> 0;
  return pick([ip.join('.'), ip.join('.') + '.', String(n), '0x' + n.toString(16), '0' + n.toString(8), ip.map((p) => '0' + p.toString(8)).join('.'), `${ip[0]}.${n & 0xffffff}`, `${ip[0]}.${ip[1]}.${n & 0xffff}`, '[' + v6() + ']', '1.2.3.4.5', '256.1.1.1', '1.2.3.09', '4294967296', '[::1', '[1.2.3.4]']);
};
const name = () => pick(['s3.example.com', 'S3.Example.COM', 'localhost', 'a b', 'a%62c', 'a%2fb', 'x_y', 'metadata.google.internal', '', '1.example', 'example.1', 'a<b', 'exa^mple', 'example.0x', 'a..b']);
const endpoint = () => pick(['https://', 'https://', 'https://', 'https://', 'http://', 'HTTPS://', 'https:/', 'https:', 'https:///', 'https:\\\\', 'ftp://', ' https://', '', 'https://user:pw@', 'https://a@b@'])
  + (rnd() < 0.5 ? literal() : name()) + pick(['', '', '', '', '/', '/path?q#h', ':443', ':9000', ':0', ':65536', ':x', ':', '?a@b', '\\x', '#@127.0.0.1']);
const endpoints = [];
for (let i = 0; i < 6000; i++) {
  answers = series(int(0, 3), () => rnd() < 0.7 ? v4() : v6());
  if (rnd() < 0.3) answers = series(int(1, 3), () => pick(['8.8.8.8', '1.1.1.1', '2606:4700::1111', '::ffff:8.8.4.4']));
  const [raw, megaRaw] = [endpoint(), pick(megaHosts)];
  endpoints.push({ raw, answers, ...await later(() => s3.assertSafeS3Endpoint(raw)), megaRaw, mega: s3.isMegaS4Endpoint(megaRaw) });
}
save('s3-endpoint', endpoints);

const RealDate = Date;
let clock = 0;
globalThis.Date = class extends RealDate { constructor(...args) { super(...(args.length ? args : [clock])); } };
let sent;
let reply;
globalThis.fetch = async (url, init) => {
  sent = { url: new URL(url).href, method: init.method, headers: init.headers };
  return new Response([204, 304].includes(reply.status) ? null : reply.body, { status: reply.status, statusText: reply.statusText, headers: reply.headers });
};
const tags = (code, message, id) => `<?xml version="1.0"?><Error>${code}${message}${id}</Error>`;
const details = () => pick(['', 'plain', '錯誤🌕'.repeat(int(1, 120)), 'a'.repeat(305), tags(
  pick(['', '<Code>NoSuchKey</Code>', '<code>InvalidAccessKeyId</code>', '<Code> &lt;A&amp;gt;B&gt; </Code>', '<Code></Code>', '<Code>x']),
  pick(['', '<Message>\n沒有&quot;這個&apos;檔案 </Message>', '<Message>a\nb</Message><Message>c</Message>']), pick(['', '<RequestId>R-1</RequestId>']))]);
answers = ['8.8.8.8'];
const requests = [];
const chars = [..."abcXYZ019-_.~!'()*+ &=%#?@:,;$台🌕é"];
for (let i = 0; i < 3000; i++) {
  clock = RealDate.UTC(2020 + int(0, 12), int(0, 11), int(1, 28), int(0, 23), int(0, 59), int(0, 59), int(0, 999));
  const config = {
    accessKeyId: 'AK' + int(1, 999), secretAccessKey: pick(['secret', '密鑰/+=', 'k'.repeat(40)]), region: pick(['eu-central-1', 'us-east-1']), prefix: '',
    endpoint: pick(['https://s3.example.com', 'https://S3.example.com:443/ignored', 'https://s3.example.com:9000', 'https://u:p@s3.example.com']), bucket: pick(['photos', 'my.bucket', 'a b']),
  };
  const key = series(int(1, 4), () => 'k' + series(int(0, 8), () => pick(chars)).join('')).join('/');
  const [method, text, contentType] = [pick(['PUT', 'GET', 'DELETE']), pick(['', 'hello', '內容'.repeat(int(1, 50))]), pick(['image/jpeg', 'application/octet-stream'])];
  reply = { status: pick([200, 200, 204, 301, 304, 307, 400, 403, 404, 404, 500, 503]), statusText: pick(['', 'Because']), body: details(), headers: { etag: '"e' + i + '"', 'content-type': pick(['image/png', 'text/plain']) } };
  const result = await later(async () => {
    if (method === 'PUT') return s3.putS3Object(config, key, Buffer.from(text), contentType);
    if (method === 'DELETE') return s3.deleteS3Object(config, key);
    const got = await s3.getS3Object(config, key);
    return { contentType: got.headers.get('content-type'), text: await got.text() };
  });
  requests.push({ now: clock, config, key, method, text, contentType, reply, sent, ...result });
}
globalThis.Date = RealDate;
save('s3-request', requests);

const magic = [[0xff, 0xd8, 0xff], [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a], [...Buffer.from('GIF87a')], [...Buffer.from('GIF89a')], [...Buffer.from('RIFF1234WEBP')],
  ...['avif', 'avis', 'heic', 'heix', 'hevc', 'hevx', 'mif1', 'isom'].map((brand) => [0, 0, 0, 32, ...Buffer.from('ftyp' + brand)]), [...Buffer.from('<svg xmlns="x">')], [...Buffer.from('II*\0')], [...Buffer.from('BM')]];
save('image-mime', series(3000, () => {
  const bytes = [...pick(magic)];
  if (rnd() < 0.3) bytes[int(0, bytes.length - 1)] = int(0, 255);
  if (rnd() < 0.2) bytes.length = int(0, bytes.length);
  if (rnd() < 0.5) bytes.push(...series(int(0, 12), () => int(0, 255)));
  const body = Buffer.from(bytes);
  return { body: body.toString('base64'), ...attempt(() => detectRasterImageMime(body)) };
}));
