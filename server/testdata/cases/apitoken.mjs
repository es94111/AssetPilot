// API Token：權限範圍、雜湊與前綴、到期時間、本文讀取與帳本選擇。
import { cross, int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const core = await lib('apiTokenCore');
const auth = await lib('apiTokenAuth');
const request = await lib('apiTokenRequestAuth');

const known = [...core.API_TOKEN_SCOPES];
const odd = ['', ' ', 'TRANSACTIONS:READ', 'transactions', 'admin', '台幣', '\u3000accounts:read\ufeff', 'accounts:read\n', '\u0085', ',', 'a,b'];
const values = [null, true, false, 0, 1, 1.5, 1e21, 1e-7, {}, { a: 1 }, [], [null], [['accounts:read']], [['accounts:read', 'x']], [[]]];
const scopeInput = (i) => {
  if (i < values.length) return values[i];
  const items = series(int(0, 5), () => rnd() < 0.8 ? pick(known) : pick([...odd, ...values]));
  if (rnd() < 0.5) return items;
  return items.map((v) => String(v)).join(pick([' ', ',', ', ', '\n', '\u3000', '\u0085', ' ,, ']));
};
save('api-token-scopes', series(3000, (i) => {
  const raw = scopeInput(i);
  const stored = typeof raw === 'string' ? raw : 'accounts:read  old:scope';
  try {
    return { raw, out: core.parseApiTokenScopes(raw), stored, column: auth.parseScopesColumn(stored) };
  } catch (e) {
    return { raw, error: e.message, status: e.status, code: e.code, stored, column: auth.parseScopesColumn(stored) };
  }
}));

const base64url = [...'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_'];
save('api-token-hash', series(2000, (i) => {
  const token = i % 10 ? 'ap_api_' + series(43, () => pick(base64url)).join('') : pick(['', 'ap_api_', 'x', 'ÿ台幣🌕', 'Bearer']) + i;
  const header = pick(['Bearer ', 'Bearer  ', 'bearer ', 'Bearer', 'Basic ', '']) + (i % 10 ? token : 'x') + pick(['', ' ', '\t']);
  return { token, hash: core.hashApiToken(token), prefix: i % 10 ? auth.tokenPrefix(token) : '', header, bearer: request.extractBearerToken(header) };
}));

// 不含「有時間但沒有時區」的寫法，它的答案取決於伺服器時區，由 Go 的測試另外核對。
const two = (n) => String(n).padStart(2, '0');
const dates = [
  true, 1, 0.5, 8.64e15, 8.64e15 + 1, -8.64e15, 1e300, 1798761600000, 1798761600000.9, 253402300800000, {}, ['2027-01-01'],
  '-000000-01-01T00:00:00Z', '+275760-09-13T00:00:00Z', '+275760-09-13T00:00:00.001Z', '-271821-04-20T00:00:00Z', '-271821-04-19T23:59:59Z', 'abc', 'null',
];
save('api-token-expiry', series(4000, (i) => {
  const time = `${two(int(0, 25))}:${two(int(0, 61))}`;
  const text = pick([2026, 2027, 2100, 9999, '0000', '+010000', '+002027'])
    + pick(['', `-${two(int(0, 13))}`, ...series(6, () => `-${two(int(0, 13))}-${two(int(0, 32))}`)]);
  const clock = pick([time, `${time}:${two(int(0, 61))}`, `${time}:30.${int(0, 99999)}`, '24:00', '24:00:00.000', '24:00:01'])
    + pick(['Z', '+08:00', '-05:30', '+00:00', '+23:59', '+24:00', '-08:60']);
  const value = i < dates.length ? dates[i] : text.length >= 10 && rnd() < 0.7 ? text + 'T' + clock : text;
  const ms = new Date(value).getTime();
  return { value, ms: Number.isNaN(ms) ? null : ms, iso: ms > 0 ? new Date(ms).toISOString() : '' };
}));

const read = async (text, headers = {}) => {
  const got = await request.readJsonBody(new Request('http://localhost/', { method: 'POST', body: text, headers }));
  return got.ok ? { body: got.body } : { status: got.response.status, error: await got.response.text() };
};
const bodies = ['', ' ', '\n\t', '\ufeff', '\ufeff{}', '{', 'null', '[]', '[{}]', '1', '"a"', 'true', '{}', ' {"a":1} ', '{"a":1,"a":2}', '{"a":1}x', '{a:1}', "{'a':1}",
  '{"a":"\\ud83c\\udf15"}', '{"a":01}', '{"a":1,}', '{"__proto__":1}', '{"a":{"b":[1,null,true]}}', '\u00a0{}', '{"a":"\n"}', 'undefined', 'NaN'];
const sizes = [65535, 65536, 65537, 65540, 70000];
const rows = [];
for (const text of bodies) rows.push({ text, ...await read(text) });
// 內容很長的案例只記錄怎麼組成，不把全文寫進檔案。
for (const [size, unit] of cross(sizes, ['a', '台'])) {
  const pad = size - 8 - (unit === '台' ? (size - 8) % 3 : 0);
  const fill = unit.repeat(pad / Buffer.byteLength(unit)) + 'b'.repeat(size - 8 - pad);
  const got = await read(`{"a":"${fill}"}`);
  rows.push({ size, unit, fill: fill.length, ...(got.status ? got : {}) });
}
while (rows.length < 2000) {
  const text = JSON.stringify({ ledgerId: pick(['a', null, 0, 12.5, false, ' b ', [1, 'x'], {}]), n: rnd() * 10 ** int(-9, 25), s: pick(['台', '🌕', '\u2028', '']) });
  const cut = (rnd() < 0.3 ? text.slice(0, int(1, text.length)) : text).toWellFormed();
  rows.push({ text: cut, ...await read(cut) });
}
save('api-json-body', rows);

const queries = ['', '?', '?ledgerId=q1', '?ledgerId=', '?ledgerId=+%20', '?ledgerId=&ledgerId=q2', '?ledgerId=q1&ledgerId=q2', '?a=1&ledgerId=%E5%B8%B3', '?ledgerId=a;b', '?ledgerId=%zz', '?ledgerId=%',
  '?ledgerId=%ff', '?ledgerid=q1', '?%6cedgerId=q3', '?ledgerId', '?x=1;ledgerId=q1', '?ledgerId=a+b=c', '?&&ledgerId=q4', '?ledgerId=%E5%B8', '?ledgerId=%00'];
const inBody = [undefined, null, '', ' b1 ', 'b1', 0, 7, 1e21, false, true, {}, [], ['b2'], [1, null, 'x']];
save('api-ledger-id', cross(['', ' ', 'h1', ' h1 ', 'q1', 'a, b', 'x', 'y'], queries, inBody).map(([header, query, ledgerId]) => {
  const body = ledgerId === undefined ? undefined : { ledgerId };
  const url = 'http://localhost/api/v1/accounts' + query;
  const headers = { get: (name) => name === 'x-ledger-id' ? header : null };
  return { header, query, body, all: new URL(url).searchParams.getAll('ledgerId'), out: request.readRequestedLedgerId({ url, headers }, body) };
}));
