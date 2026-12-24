// Webhook 的網址與 IP 檢查、事件內容、簽章、重試間隔與主密鑰格式。
import { cross, int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const core = await lib('apiTokenCore');
const { buildTransactionEventData } = await lib('transactionWebhooks');
const { toIsoUtc } = await lib('userTime');
const rejected = (fn) => {
  try {
    return { out: fn() };
  } catch (e) {
    if (!(e instanceof core.ApiTokenError)) throw e;
    return { error: e.message, code: e.code, status: e.status };
  }
};

const octet = () => pick([0, 1, 2, 9, 10, 11, 63, 64, 88, 99, 100, 113, 127, 128, 168, 169, 172, 192, 198, 203, 223, 224, 240, 254, 255, int(0, 255)]);
// 每個保留網段的頭尾，以及往外一個位址。
const edges = [
  [0, 8], [0x0a000000, 8], [0x64400000, 10], [0x7f000000, 8], [0xa9fe0000, 16], [0xac100000, 12], [0xc0000000, 24], [0xc0000200, 24],
  [0xc0586300, 24], [0xc0a80000, 16], [0xc6120000, 15], [0xc6336400, 24], [0xcb007100, 24], [0xe0000000, 4], [0xf0000000, 4],
].flatMap(([base, bits]) => [base - 1, base, base + 1, base + 2 ** (32 - bits) - 1, base + 2 ** (32 - bits)])
  .filter((n) => n >= 0 && n <= 0xffffffff).map((n) => [n >>> 24, (n >>> 16) & 255, (n >>> 8) & 255, n & 255]);
const v4 = () => (rnd() < 0.5 ? pick(edges) : [octet(), octet(), octet(), octet()]).join('.');
const hexPair = (ip) => { const [a, b, c, d] = ip.split('.').map(Number); return [(a << 8 | b).toString(16), (c << 8 | d).toString(16)]; };
const group = () => pick(['0', '0', '1', 'ffff', 'fe80', 'fd00', 'fec0', 'ff02', '2001', '2002', '2606', '3fff', '0fff', '1000', '64', 'ff9b', 'db8', '1ff', '200', int(0, 65535).toString(16)]);
const v6 = () => {
  const ip = v4();
  const [hi, lo] = hexPair(ip);
  return pick([
    () => `::ffff:${ip}`, () => `::ffff:${hi}:${lo}`, () => `::${ip}`, () => `::${hi}:${lo}`, () => `::ffff:0:${ip}`, () => `64:ff9b::${ip}`,
    () => `64:ff9b::${hi}:${lo}`, () => `64:ff9b:1::${hi}:${lo}`, () => `2002:${hi}:${lo}::`, () => `2002:${hi}:${lo}::1`, () => `::${group()}`, () => `${group()}::`,
    () => `${group()}:${group()}::${group()}`, () => series(8, group).join(':'), () => series(8, () => '0').join(':'), () => `0:0:0:0:0:0:0:${group()}`,
    () => `0:0:0:0:0:ffff:${hi}:${lo}`, () => `2001:${group()}::${group()}`, () => `3fff:${group()}::1`, () => series(6, group).join(':') + ':' + ip,
  ])();
};
const oddIP = ['', ' ', '::', '::1', 'fe80::1%en0', '1.2.3.4%1', '1.2.3', '1.2.3.4.5', '256.1.1.1', '010.0.0.1', '0177.0.0.1', '0x7f.0.0.1', '1:2', '1::2::3', ':', ':1.2.3.4', '1:2:3:4:5:6:7:8:9',
  '12345::', 'g::1', 'example.com', '[::1]', '[2606:4700::1111]', ' 8.8.8.8 ', '\ufeff8.8.8.8', '::FFFF:7F00:1', '２１３.1.1.1', '::1.2.3', '1:2:3:4:5:6:7::', '1:2:3:4:5:6:7::8', '::256.1.1.1', '2130706433'];
save('webhook-ip', [...oddIP, ...edges.map((e) => e.join('.')), ...series(3000, () => (rnd() < 0.35 ? v4() : v6()))]
  .map((ip) => ({ ip, blocked: core.isBlockedIpAddress(ip) })));

const names = ['example.com', 'EXAMPLE.com', 'example.com.', 'example.com..', 'a.b.example.co.jp', 'a_b.example.com', '-a.example.com', 'ab--c.example.com', 'localhost', 'LOCALHOST.', 'localhost..', 'foo.localhost',
  'localhost.localdomain', 'ip6-loopback', 'printer.local', 'local', 'notlocal', 'xlocalhost', '1.example.com', 'example.1', 'example.0x1', 'example.0xg', '127.1', '127.0.1', '0x7f.1', '0x7f000001', '017700000001',
  '2130706433', '4294967295', '4294967296', '134744072', '8.8.8.8', '08.8.8.8', '010.8.8.8', '1.2.3.4.5', '1..2', '.example.com', 'exa mple.com', 'exa%20mple.com', '%6cocalhost', '%31%32%37.0.0.1', '%zz.com', 'a%00b.com',
  'ａ.example.com', 'ｌｏｃａｌｈｏｓｔ', '１２７.0.0.1', '127。0。0。1', '例え.jp', '例え。テスト', 'bücher.example', 'BÜCHER.example', 'straße.de', '台灣.tw', 'ı.com', '\u00adlocalhost', '\u00ad', 'loc\u200balhost', 'ⓔxample.com', '①②⑦.0.0.1',
  'e\u0301.com', 'пример.рф', '🌕.example', '\ufffd.com', '', ' ', 'a|b.com', 'a^b.com', 'a<b.com', 'a>b.com', 'a[b.com', 'a]b.com', 'a*b.com', "a'b.com", 'a,b.com', 'a;b.com', 'a=b.com', 'a\x7fb.com', 'a\x01b.com', 'a`b.com', 'a{b}.com', 'a"b.com', 'a!b.com', 'a~b.com', 'a+b.com'];
const literals = () => pick([v4, () => `[${v6()}]`, () => `[${pick(oddIP)}]`, () => pick(names), () => pick(names), () => pick(names)])();
const ports = ['', '', '', ':', ':443', ':0443', ':80', ':8443', ':0', ':65535', ':65536', ':99999999999999999999', ':8a', ':-1', ': 80', ':80:90', ':٣'];
const auths = ['', '', '', '', '', '', '@', ':@', 'user@', 'user:pass@', ':pass@', 'a@b@', 'us%40er@'];
const paths = ['', '/', '/hooks', '/hooks?tenant=a', '/a/../b', '/a/./b/.', '/a/b/..', '/../../x', '/%2e%2E/x', '/a/%2e/', '\\win\\path', '/a b', '/台灣?名=值#段落', '/a?b=c d\'"<>`{}|^\\', '/p^q`r{s}t|u"v<w>x\'y~z', '/%zz%4', '//x', '/a//b', '?q', '?', '#', '#a b`<>"', '?a#b?c', '/a%2Fb;c=1:2@3',
  '/\u007f\u0001', '/🌕/', '/tab\there', '/line\nbreak', '/*!$&()+,=~[]', '/x?[]{}|~^'];
// nosemgrep: javascript.lang.security.detect-insecure-websocket.detect-insecure-websocket -- 測試資料，確認這種網址會被拒絕
const schemes = ['https://', 'https://', 'https://', 'https://', 'https://', 'https://', 'https://', 'https://', 'HTTPS://', 'https:', 'https:/', 'https:///', 'https:\\\\', 'http://', 'ws://', 'ftp://', 'foo://', 'file://', 'foo:', 'mailto:', 'javascript:', '//', '', 'https//', '1https://', 'ht tps://', ' https://', 'h\nttps://'];
const raws = [null, 0, 1, true, false, [], ['https://example.com'], {}, '', '   ', '\ufeff', 'https://example.com/' + 'a'.repeat(2028), 'https://example.com/' + 'a'.repeat(2029), 'https://example.com/' + '🌕'.repeat(1014), 'https://example.com/' + '🌕'.repeat(1015),
  '\u0000https://example.com', 'https://example.com\u0000', 'not-a-url', 'https://', 'https:example.com', 'https://example.com:443?x', '\u3000https://example.com/\u3000'];
save('webhook-url', [
  ...raws, ...cross(['https://'], [...names, '[::1]', '[::ffff:127.0.0.1]', '[64:ff9b::7f00:1]', '[2002:a9fe:a9fe::]', '[2001:4860:4860::8888]', '[2001:0DB8:0:0:1:0:0:1]', '[1:0:0:2:0:0:0:3]', '[::1', '::1]', '[::1]x', '[::1%25en0]'], ['', ':8443/hooks']).map((v) => v.join('')),
  ...cross(['https://example.com', 'https://8.8.8.8:8443'], paths).map((v) => v.join('')), ...cross(schemes, ['example.com/a', '127.0.0.1', 'a b', '', 'u:p@h.com', 'h.com:x']).map((v) => v.join('')),
  ...series(4000, () => pick(schemes) + pick(auths) + literals() + pick(ports) + pick(paths)),
].map((raw) => {
  const answer = rejected(() => core.validateWebhookUrl(raw));
  if (answer.out === undefined) return { raw, ...answer };
  const url = new URL(answer.out);
  return { raw, ...answer, hostname: url.hostname.replace(/^\[|\]$/g, ''), host: url.host, port: url.port || '443', target: url.pathname + url.search };
}));

const eventNames = [...core.WEBHOOK_EVENTS, ...core.WEBHOOK_EVENTS, ' transaction.created ', 'transaction.archived', '', ' ', null, 0, 1.5, true, false, {}, [], ['transaction.created']];
save('webhook-events', [undefined, null, '', ' , ', 0, 5, true, false, {}, [], ...series(2200, () => {
  const list = series(int(0, 4), () => pick(eventNames));
  return rnd() < 0.6 ? list : list.map(String).join(pick([',', ' ', ', ', '\u3000', '\n']));
})].map((raw) => ({ raw: raw ?? null, ...rejected(() => core.parseWebhookEvents(raw)) })));

const notes = ['', '午餐', 'a"b\\c', '<b>&\u2028\u2029', '\b\f\n\r\t\u0000\u001f\u007f', '🌕 滿月', 'https://a/b?c=d&e', '\ufeff', "it's"];
const amounts = [0, -0, 1, -1, 0.1, 0.1 + 0.2, 250, 33.335, 1e-6, 1e-7, 1.5e-9, 123456789012, 9007199254740991, 1e20, 1e21, 1.25e22, 5e-324, 1.7976931348623157e308];
save('webhook-payload', series(3000, (i) => {
  const row = {
    id: 'tx' + i, type: pick(['expense', 'income', 'transfer_out', '']), amount: rnd() < 0.5 ? pick(amounts) : rnd() * 10 ** int(-9, 23), currency: pick(['TWD', 'USD', '', null]),
    date: pick(['2026-01-02', '']), account_id: pick([null, '', 'acc1']), category_id: pick([null, '', 'cat1']), note: series(int(0, 3), () => pick(notes)).join(''),
  };
  const [id, type, now, secret, seconds] = ['evt' + i, pick(core.WEBHOOK_EVENTS), int(0, 4102444800000), pick(['whsec_a', '密鑰', 'k'.repeat(100)]), int(0, 4102444800)];
  const payload = JSON.stringify({ id, type, createdAt: toIsoUtc(now), data: buildTransactionEventData(row) });
  return { ...row, event: type, eventId: id, now, secret, seconds, payload, signature: core.signWebhookPayload(secret, payload, seconds) };
}));

save('webhook-retry', cross(series(8, (i) => i), [0, 1, 100, 101, 199, 200, 204, 299, 300, 304, 399, 400, 401, 403, 404, 408, 409, 410, 422, 425, 428, 429, 430, 431, 451, 499, 500, 501, 502, 503, 504, 599, 600, 999], series(8, (i) => i * 123456789))
  .map(([attempt, status, now]) => ({ attempt, status, now, retry: core.isRetryableStatus(status), at: core.nextRetryAt(attempt, now) })));

const bytes = (n) => Buffer.from(series(n, () => int(0, 255)));
save('webhook-master', series(2200, () => {
  const key = bytes(pick([0, 1, 16, 31, 32, 32, 32, 33, 48, 64]));
  const text = pick([() => key.toString('hex'), () => key.toString('hex').toUpperCase(), () => key.toString('hex') + 'a', () => key.toString('base64'), () => key.toString('base64url'), () => key.toString('base64').replace(/=+$/, ''),
    () => key.toString('base64') + '=', () => key.toString('base64').slice(0, -2), () => key.toString('base64') + '\n', () => 'old-short-key', () => 'g'.repeat(int(40, 64)), () => '主密鑰'.repeat(20), () => key.toString('base64url') + '_-'])();
  const { out, ...failed } = rejected(() => core.encryptWebhookSecretWithMaster('whsec_測試', text));
  return { key: text, ok: out !== undefined, ...failed, ...(out ? { $payload: out } : {}) };
}));
