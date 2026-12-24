// 後台設定、排程報表、統計信、NTP 與來源憑證。資料庫、DNS、UDP 都是記憶體裡的替身，不會連線。
import crypto from 'node:crypto';
import dgram from 'node:dgram';
import dns from 'node:dns/promises';
import { EventEmitter } from 'node:events';
import { registerHooks, syncBuiltinESMExports } from 'node:module';
import { attempt, cross, int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

// ── 統計信：統計程式的查詢改由每一筆案例的資料回答 ──
registerHooks({
  resolve(specifier, context, next) {
    if (specifier === './db' && /\/(statsEmailReport|accountHelpers|stockHoldings)\.ts$/.test(context.parentURL)) {
      return { shortCircuit: true, format: 'module', url: 'data:text/javascript,' + encodeURIComponent(
        'export const queryAll = (...a) => globalThis.answerAll(...a); export const queryOne = (...a) => globalThis.answerOne(...a);\n' +
        'export const getDB = () => { throw new Error("不應該寫入"); }; export const saveDB = getDB;') };
    }
    return next(specifier, context);
  },
});
const { buildUserStatsReport, renderStatsEmailHtml } = await lib('statsEmailReport');
const zones = ['Asia/Taipei', 'America/Los_Angeles', 'Europe/London', 'Pacific/Auckland', 'Pacific/Kiritimati', 'Asia/Kolkata', 'America/St_Johns', 'UTC', 'Pacific/Pago_Pago'];
const realNow = Date.now;
const moment = () => Date.parse('2024-01-01T00:00:00Z') + Math.floor(rnd() * 4 * 366 * 86400_000);
const text = () => pick(['早餐', '<b>粗體</b>', 'A&B "引號" \'單\'', '', '{date} {month} {sendDate}', '{start}~{end}{weekday}', '$& $1', '🍜 拉麵', '&amp;', '一般備註\n換行']);
const money = () => pick([0, 0, 0.4, 0.5, 1.5, 999.5, 1000, 1234567.891, int(1, 100000), int(1, 1e7) / 100, rnd() * 1e6, 1e15, 1e21]);
const signed = () => pick([-0.4, -0.5, -1, -1234.5, -1e6, 0, money(), money()]);
// 後來才加的欄位用自己的亂數，不動到共用的亂數，其他群組的案例才不會跟著改變。
let extra = 46;
const more = (list) => list[(extra = (extra * 48271) % 2147483647) % list.length];
save('stats-email', series(2200, (i) => {
  const freq = ['daily', 'weekly', 'monthly'][i % 3];
  const [now, tz] = [moment(), pick(zones)];
  const c = {
    now, freq, tz, name: pick([text(), '王小明', '']), email: pick(['a@example.test', '<x>@example.test', '@example.test', '']),
    totals: { monthIncome: money(), monthExpense: money(), compareIncome: money(), compareExpense: money(), periodIncome: money(), periodExpense: money() },
    accounts: series(pick([0, 1, 3, 6]), (n) => ({ id: 'a' + n, initialBalance: signed(), currency: pick(['TWD', 'USD', 'JPY', '', '<i>']), excludeFromTotal: pick([0, 0, 0, 1]) })),
    entries: [], categories: series(pick([0, 1, 5]), () => ({ name: text() || '未分類', color: pick(['#ff0000', '#ABC', 'red', '#12345678', '#123456789', '"><script>', '']), total: money() })).sort((a, b) => b.total - a.total),
    recent: series(pick([0, 1, 8]), () => ({ type: pick(['income', 'expense']), amount: money(), date: '2026-0' + int(1, 9) + '-11', note: text(), category: text() })),
    days: [], stocks: series(pick([0, 0, 1, 3]), (n) => ({ id: 's' + n, market: more(['TW', 'TW', 'US', '']), currentPrice: pick([0, 12.5, 587, rnd() * 1000]) })), trades: [], dividends: [],
    rates: { TWD: 1, USD: more([30, 31.1234, 0.5]), JPY: more([0.2, 0.2134]) },
  };
  const entry = (accountId, type, amount) => ({ accountId, type, amount, currency: more(['TWD', 'USD', 'usd', 'JPY', '']), originalAmount: more([0, 0, 12.5, 99999.99]) });
  c.entries = c.accounts.filter(() => rnd() < 0.7).flatMap(({ id }) => {
    const total = signed();
    return [entry(id, total < 0 ? 'expense' : 'income', Math.abs(total)),
      ...series(more([0, 1, 3]), () => entry(id, more(['income', 'expense', 'transfer_in', 'transfer_out']), more([0.5, 1000, 33.33, 1234567.891])))];
  });
  for (const { id } of c.stocks) {
    c.trades.push(...series(int(0, 6), () => ({ stockId: id, date: '2026-0' + more([1, 1, 2]) + '-05', type: rnd() < 0.65 ? 'buy' : 'sell', shares: pick([1, 10, 1000, 0.5, rnd() * 100]), price: pick([0, 10, 33.3, rnd() * 900]), fee: pick([0, 20, 1.5]), tax: pick([0, 3]) })).sort((a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : 0)));
    c.dividends.push(...series(more([0, 0, 1, 2]), (n) => ({ stockId: id, id: 'd' + id + n, date: '2026-0' + more([1, 2]) + '-05', shares: more([1, 10, 61.7]) })));
    for (const t of c.trades.filter((t) => t.stockId === id && t.type === 'buy' && t.price === 0)) {
      t.note = more(['', '[SYNTH] 股票股利配發', '尾牙抽中']);
      t.linkedDividendID = more(['', 'd' + id + '0']);
    }
  }
  const sums = ['monthIncome', 'monthExpense', 'compareIncome', 'compareExpense', 'periodIncome', 'periodExpense'].map((k) => c.totals[k]);
  const ranges = [];
  let categoryCalls = 0;
  globalThis.answerOne = (sql, params) => {
    if (sql.includes('FROM exchange_rates')) return { rate_to_twd: String(c.rates[params[1]]) };
    ranges.push(params.slice(1).join(' '));
    return { total: sums[ranges.length - 1] };
  };
  globalThis.answerAll = (sql, params) => {
    if (sql.includes('WHERE account_id = ?')) return c.entries.filter((e) => e.accountId === params[0]).map((e) => ({ ...e, original_amount: e.originalAmount }));
    if (sql.includes('FROM accounts')) return c.accounts.map((a) => ({ id: a.id, initial_balance: a.initialBalance, currency: a.currency, exclude_from_total: a.excludeFromTotal }));
    if (sql.includes('LEFT JOIN categories pc')) return (categoryCalls++ === 0) === (freq !== 'monthly') ? c.categories : [];
    if (sql.includes('cat_name')) return c.recent.map((t) => ({ ...t, cat_name: t.category }));
    if (sql.includes('GROUP BY date')) {
      if (freq === 'weekly') {
        const start = Date.parse(params[1] + 'T00:00:00Z');
        c.days = series(7, (n) => ({ date: new Date(start + n * 86400_000).toISOString().slice(0, 10), income: money(), expense: money() })).filter(() => rnd() < 0.6);
      }
      return c.days;
    }
    if (sql.includes('FROM stock_transactions')) return c.trades.filter((t) => t.stockId === params[0]).map((t) => ({ ...t, linked_dividend_id: t.linkedDividendID }));
    if (sql.includes('FROM stock_dividends')) return c.dividends.filter((d) => d.stockId === params[0]).map((d) => ({ ...d, stock_dividend_shares: d.shares }));
    if (sql.includes('FROM stocks')) return c.stocks.map((s) => ({ id: s.id, market: s.market, current_price: s.currentPrice }));
    throw new Error('沒有準備這個查詢的答案：' + sql);
  };
  Date.now = () => now;
  const stats = buildUserStatsReport('owner', freq, tz);
  const html = renderStatsEmailHtml(c.name, c.email, stats);
  Date.now = realNow;
  return { ...c, ranges, subject: stats.subject, html };
}));

// ── 排程是否到期 ──
const { shouldRunSchedule } = await lib('scheduler');
save('schedule-due', series(6000, () => {
  const [now, tz] = [moment(), pick([...zones, ''])];
  const row = {
    enabled: pick([1, 1, 1, 1, 0]), notify_email: pick([1, 1, 1, 1, 0]), freq: pick(['daily', 'weekly', 'monthly', 'monthly', 'off']),
    hour: int(0, 23), minute: pick([0, int(0, 59)]), weekday: int(0, 6),
    day_of_month: pick([0, 1, int(0, 28), new Date(now).getUTCDate(), new Date(now + 86400_000).getUTCDate() === 1 ? 0 : 28]),
    last_run: pick([0, now - int(0, 48) * 3600_000, now - int(0, 86400_000)]),
  };
  if (rnd() < 0.5) row.weekday = new Date(now).getUTCDay();
  if (rnd() < 0.5) row.hour = 0;
  return { now, tz, row, out: shouldRunSchedule(row, tz, now) };
}));

// ── 後台設定與舊版報表排程的部分更新 ──
const safe = await lib('adminSafeUpdates');
const odd = [null, true, false, 0, 1, -1, 1.5, 10, 23, 24, 28, 29, 1440, 1441, 1e21, '', '9', 'security', [], ['a'], [1], [null], {}, 'daily'];
const object = (fields) => Object.fromEntries(Object.entries(fields).filter(() => rnd() < 0.35).map(([k, good]) => [k, rnd() < 0.75 ? pick(good) : pick(odd)]));
const lists = ['a@example.test', 'a@example.test\n*@example.test', ['b@example.test', '203.0.113.10'], [], ''];
const whole = [null, [], 'x', 3, true, {}, { unknown: 1 }];
save('settings-update', series(5000, (i) => {
  const body = i < whole.length ? whole[i] : object({
    publicRegistration: [true, false], allowedRegistrationEmails: lists, adminIpAllowlist: lists,
    routeAuditMode: ['security', 'extended', 'minimal'], transactionPhotoStorage: ['', 'local', 's3', ' s3 ', '\u3000local\ufeff', 'S3'],
    transactionPhotoMaxBytes: [0, 100, 10485760], stockAutoUpdateEnabled: [true, false], stockAutoUpdateIntervalMin: [1, 5, 1440],
  });
  return { body, out: safe.parseSystemSettingsUpdate(body) };
}));
save('legacy-schedule', series(5000, (i) => {
  const body = i < whole.length ? whole[i] : object({
    freq: ['off', 'daily', 'weekly', 'monthly', 'DAILY'], hour: [0, 9, 23], weekday: [0, 6], dayOfMonth: [1, 28],
    userIds: [[], ['u1'], [' u2 ', 'u1', 'u2', '', '\u3000'], series(50, (n) => 'u' + n), series(51, (n) => 'u' + n), series(60, () => 'u1')],
  });
  const current = { freq: pick(['off', 'daily', 'weekly']), hour: int(0, 23), weekday: int(0, 6), dayOfMonth: int(1, 28), userIds: pick([[], ['u1', 'u2']]) };
  return { body, current, out: safe.parseLegacyReportScheduleUpdate(body, current, 50) };
}));

// ── 路由直接使用的 JavaScript 轉換：Number.parseInt 與 new Date(字串) ──
const digits = ['5', ' 7', '12abc', '-3', '+4', '1e3', '0x1f', '', 'abc', '5.9', '-0', '\ufeff8', '99999999999999999999', '9'.repeat(400), '٣'];
save('js-int', series(2000, () => {
  const value = pick([pick(digits), int(-100, 100), rnd() * 100, 1e21, 1e-7, -0.5, null, true, false, pick(digits) + int(0, 99)]);
  const [min, max] = pick([[0, 23], [0, 59], [0, 6], [0, 28], [1, 28]]);
  const n = Number.parseInt(value, 10);
  return { value, min, max, out: Number.isFinite(n) ? Math.min(max, Math.max(min, n)) : null };
}));
const two = (n) => String(n).padStart(2, '0');
save('js-date', series(5000, () => {
  const date = pick(['2026', `2026-${two(int(0, 13))}`, ...series(6, () => `${int(2024, 2028)}-${two(int(0, 13))}-${two(int(0, 32))}`)]);
  const time = pick(['', ...series(8, () => `${two(int(0, 25))}:${two(int(0, 60))}` + pick(['', ':' + two(int(0, 60)), ':' + two(int(0, 59)) + '.' + pick(['1', '12', '123', '123456', '999999', ''])]))]);
  // 用空格分隔時 V8 會猜測不完整的時區，Go 一律拒絕，所以不列入。
  const separator = pick(['T', 'T', 'T', ' ']);
  const zone = pick(['', 'Z', 'Z', '+08:00', '-05:30', '+0800', ...(separator === 'T' ? ['+24:00', '+08'] : [])]);
  const value = time ? date + separator + time + zone : pick([date, date, 'abc', '', '1700000000000']);
  const ms = new Date(value).getTime();
  return { value, out: Number.isNaN(ms) ? null : ms };
}));

// ── NTP ──
let answer;
dns.lookup = async () => answer.addresses.map((address) => ({ address, family: 4 }));
dgram.createSocket = () => Object.assign(new EventEmitter(), {
  close() {}, unref() {},
  send(packet, offset, length, port, ip, done) {
    answer.sent = [packet.toString('hex'), port, ip].join(' ');
    done(null);
    queueMicrotask(() => this.emit('message', Buffer.from(answer.reply, 'hex')));
  },
});
syncBuiltinESMExports();
const ntp = await lib('ntp');
const octet = () => pick([0, 1, 8, 10, 64, 100, 113, 127, 128, 168, 169, 172, 192, 198, 203, 223, 224, 254, 255, 256, int(0, 255)]);
const special = ['0.0.0.0', '10.1.2.3', '100.64.0.1', '100.128.0.1', '127.0.0.1', '169.254.1.1', '172.16.0.1', '172.32.0.1', '192.168.1.1', '192.0.0.1', '192.0.1.1',
  '192.0.2.1', '198.18.0.1', '198.19.9.9', '198.20.0.1', '198.51.100.1', '203.0.113.1', '203.0.114.1', '224.0.0.1', '255.255.255.255', '8.8.8.8', '08.8.8.8', '1.2.3', '1.2.3.4.5',
  '', '  ', 'localhost', 'a.localhost', 'x.local', 'db.internal', 'Pool.NTP.org', ' time.google.com ', 'pool.ntp.org.', 'pool..org', '-a.org', 'a-.org', 'a_b.org', 'single', '::1',
  'http://x.org', 'a\\b.org', 'u@x.org', 'x.org:123', 'a'.repeat(63) + '.org', 'a'.repeat(64) + '.org', ('a'.repeat(60) + '.').repeat(4) + 'orgabcdefg', '台灣.tw', 'İ.org', 'K.org', '1.2', '.', '..'];
save('ntp-host', [...special.map((host) => host), ...series(3000, () => rnd() < 0.7 ? series(4, octet).join('.') : pick(special) + pick(['', '.', ' ', '.org', '-']))]
  .map((host) => ({ host, ...attempt(() => ntp.validateNtpHost(host)) })));

const replies = [];
for (let i = 0; i < 2500; i++) {
  const sentAt = moment();
  const receivedAt = sentAt + int(0, 3000);
  const packet = Buffer.alloc(pick([48, 48, 48, 48, 48, 68, 47, 0]));
  if (packet.length >= 48) {
    packet[0] = pick([0x1c, 0x1c, 0x1c, 0x24, 0x64, 0xdc, 0x1b]);
    packet[1] = pick([1, 2, 2, 3, 16, 0]);
    for (const at of [32, 40]) {
      if (rnd() < 0.08) continue; // 沒有填時間
      packet.writeUInt32BE((Math.trunc(sentAt / 1000) + 2208988800 + int(-5, 5)) >>> 0, at);
      packet.writeUInt32BE(Math.floor(rnd() * 2 ** 32), at + 4);
    }
  }
  const [host, ip] = pick([['pool.ntp.org', '8.8.4.4'], ['8.8.8.8', '8.8.8.8'], ['Clock.Example.TEST', '192.0.1.1']]);
  answer = { reply: packet.toString('hex'), addresses: pick([[ip], [ip], [ip], [ip, '1.1.1.1'], [ip, '10.0.0.1'], []]) };
  const clock = [sentAt, receivedAt];
  Date.now = () => clock.shift();
  let result;
  try {
    result = { out: await ntp.queryNtp(host) };
  } catch (error) {
    result = { error: error.message };
  }
  Date.now = realNow;
  replies.push({ host, sentAt, receivedAt, ...answer, ...result });
}
save('ntp-reply', replies);

// ── 憑證：用固定的公鑰組出各種名稱，不需要私鑰，簽章是假的 ──
const der = (tag, ...parts) => {
  const body = Buffer.concat(parts);
  const size = body.length < 128 ? [body.length] : body.length < 256 ? [0x81, body.length] : [0x82, body.length >> 8, body.length & 255];
  return Buffer.concat([Buffer.from([tag, ...size]), body]);
};
const hex = (s) => Buffer.from(s, 'hex');
const oids = ['550403', '550406', '550408', '550407', '55040a', '55040b', '550405', '550409', '55040c', '550404', '55042a', '55042b', '55042c', '55042e', '550441', '55040d', '55040f', '550411',
  '550461', '2a864886f70d010901', '2a864886f70d010902', '0992268993f22c640119', '0992268993f22c640101', '2b0601040182373c020103', '2b0601040182373c020102', '2b0601040182373c020101', '2a03040506'];
const values = ['Example', 'Example, Inc.', ' 前後空白 ', '#hash', 'a+b=c;d<e>"f"\\g', '台灣 🌕', 'tab\there', 'x', 'line\nbreak', '#', ' ', 'é'];
const attribute = () => {
  const value = pick(values);
  const latin = [...value].every((c) => c.codePointAt(0) < 256);
  const body = pick([
    der(0x0c, Buffer.from(value)), der(0x0c, Buffer.from(value)), der(0x13, Buffer.from('Plain Text 09')),
    der(0x16, Buffer.from('mail@example.test')), der(0x1e, Buffer.from([...value].filter((c) => c.length === 1).join(''), 'utf16le').swap16()),
    ...(latin ? [der(0x14, Buffer.from(value, 'latin1'))] : []),
  ]);
  return der(0x30, der(6, hex(pick(oids))), body);
};
const name = () => der(0x30, ...series(pick([0, 1, 2, 4, 6]), () => der(0x31, ...series(pick([1, 1, 1, 2]), attribute))));
const stamp = () => {
  const iso = new Date(Date.parse('1990-01-01T00:00:00Z') + Math.floor(rnd() * 90 * 366 * 86400) * 1000).toISOString().replace(/[-:T]|\.\d+/g, '');
  return iso >= '2050' ? der(0x18, Buffer.from(iso)) : der(0x17, Buffer.from(iso.slice(2)));
};
const ed25519 = der(0x30, hex('06032b6570'));
const certificate = () => der(0x30,
  der(0x30, der(0xa0, der(2, Buffer.from([2]))), der(2, Buffer.from([int(1, 127), int(0, 255)])), ed25519, name(), der(0x30, stamp(), stamp()), name(),
    der(0x30, ed25519, der(3, Buffer.alloc(33, 7).fill(0, 0, 1)))),
  ed25519, der(3, Buffer.alloc(65, 1).fill(0, 0, 1)));
const armor = (body, eol = '\n') => '-----BEGIN CERTIFICATE-----' + eol + body + eol + '-----END CERTIFICATE-----';
const wrapped = (bytes, eol = '\n') => bytes.toString('base64').replace(/(.{64})(?=.)/g, '$1' + eol);
save('origin-cert', series(2500, (i) => {
  const bytes = certificate();
  const good = armor(wrapped(bytes));
  const pem = i % 3 ? good : pick([
    armor('不是 base64!!'), armor(''), armor(Buffer.from('hello world').toString('base64')), armor(wrapped(bytes.subarray(0, int(1, bytes.length - 1)))),
    '-----BEGIN CERTIFICATE----- abc -----END CERTIFICATE-----', '-----BEGIN CERTIFICATE-----' + bytes.toString('base64') + '-----END CERTIFICATE-----',
    armor(bytes.toString('base64')), '說明文字\n' + good + '\n尾端文字', armor(wrapped(bytes, '\r\n'), '\r\n'), good.replaceAll('\n', '\n  '), armor(good.split('\n')[1].slice(0, 40) + '*'),
    '-----END CERTIFICATE-----\n-----BEGIN CERTIFICATE-----', armor('AAAA') + '\n' + good, good + '\n' + armor('AAAA'), armor(wrapped(Buffer.concat([bytes, Buffer.from([1, 2, 3])]))),
    '-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----\n' + good, armor(Buffer.from([0x30, 3, 2, 1, 1]).toString('base64')), armor('MIID'),
  ]);
  return {
    pem, ...attempt(() => {
      const c = new crypto.X509Certificate(pem);
      return { subject: c.subject, issuer: c.issuer, validFrom: c.validFrom, validTo: c.validTo, fingerprint256: c.fingerprint256 };
    }),
  };
}));

// ── 排程的收件方式與刪除憑證的參數 ──
const { reportDeliveryInputError } = await lib('reportScheduleDelivery');
const { resolveOriginCertDeleteTarget } = await lib('originCertDelete');
const inputs = [undefined, null, true, false, 0, 1, '', 'true', [], {}, 'cert', 'key'];
save('report-delivery', cross(inputs, inputs, inputs, [0, 1]).map(([notifyLine, notifyEmail, enabled]) => {
  const body = { notifyLine, notifyEmail, enabled };
  return { body, out: reportDeliveryInputError(body) };
}));
const targets = [null, '', 'cert', 'key', 'CERT', 'ca', 'all', ' key'];
save('cert-delete', series(2000, () => {
  const [target, confirm] = [pick(targets), pick([null, '', 'DELETE_ORIGIN_KEY', 'delete_origin_key', 'yes'])];
  return { target, confirm, out: resolveOriginCertDeleteTarget(target, confirm) };
}));
