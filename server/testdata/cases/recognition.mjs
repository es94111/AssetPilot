// 手機通知的遮蔽、判斷與欄位核對，辨識服務網址，以及收據文字的解析。
import { attempt, cross, int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const { __setNowMs } = await lib('userTime');
const { notificationSources } = await lib('notificationSources');
const core = await lib('notificationRecognitionCore');
const { normalizeNotificationEndpoint } = await lib('notificationRecognitionProvider');
const ocr = await lib('receiptOcrCore');
const { decodeReceiptOcrUpload } = await lib('receiptOcrRequest');

const now = Date.parse('2026-11-26T04:20:00.000Z');
const some = (parts, a, b, glue = '') => series(int(a, b), () => pick(parts)).join(glue);
const digits = (a, b) => series(int(a, b), () => int(0, 9)).join('');

// 遮蔽規則大多有前後條件，用會互相影響的小片段隨機拼接。
const bits = [
  () => digits(1, 6), () => digits(4, 4), () => digits(10, 20), () => pick(['*', '**', '****', '•', '••••', '×', 'x', 'xx', 'XXXX', '＊', '●']), () => pick([' ', '-', '\t', ' - ', '', '\u3000', '\u00a0', '\n']),
  () => pick(['卡號', '卡片', '信用卡', '金融卡', '簽帳卡', '帳號', '帳戶', '賬號', 'Card', 'card number', 'ACCOUNT', 'account number', 'cards']), () => pick(['末四碼', '末4碼', '末碼', '尾號', 'ending in', 'Last Four', '末五碼']),
  () => pick([':', '：', '#', '(', '（', '【', '[', ')', '】', '.', ',', '，', '。']), () => pick(['A123456789', 'b200000000', 'A323456789', 'AB123456789', '0912345678', '0912-345-678', '0912 345678', '09123456789', '+886912345678']),
  () => pick(['https://a.tw/x?y=1', 'HTTP://A', 'https:// a', 'a@b.co', 'a.b+c@d-e.example.com', 'a@b', '@b.co', 'a@b.c0']), () => pick(['元', '\u0001', '\u007f', '\u000b', '🌕', 'a', 'Z', '_', '中']),
  () => series(4, () => digits(4, 4)).join(pick(['-', ' ', '', '--'])), () => digits(4, 4) + pick(['-', ' ', '']) + '****' + pick(['-', ' ', '']) + '****' + pick(['-', ' ', '']) + digits(2, 7),
];
const noise = (a, b) => series(int(a, b), () => pick(bits)()).join('');
save('notice-redact', series(6000, () => { const text = noise(1, 9); return { text, out: core.redactNotificationText(text) }; }));

const money = () => pick(['NT$75', 'NT$1,255.50', 'ＮＴ＄１,２５５.５０', 'TWD 1,000', 'USD12.34', 'US$ 12.34', 'JP¥2,000', '2,000 日圓', '台幣 300 元', '300元', '300元整', '$75', 'EUR75', '€ 9.99', 'CHF: 35.50', 'A$8.50', 'AU$8.5', 'CA $7', 'S$6.20', 'HK$88',
  '港幣 88', '₩12000', '韓元12000', 'RMB 66', 'XRMB 66', '人民幣66', '£5', '英鎊 5', '澳幣 20', '1,23', '12,345,678', '0.5', '.5', '5.', '1234567890', '金額：500', 'amount: 42', 'AMOUNT 42.10', '12.345', '1,234.5', 'ABC 100', 'ABCD 100', '100 TWD', '100TWDX']);
const verbs = ['消費', '刷卡', '交易', '付款', '支付', '扣款', '授權成功', 'purchase', 'Paid', 'payment', 'transaction', 'Card spend', 'debited', 'repaid', ''];
const stops = ['OTP', 'one-time password', 'verification code', 'refunded', 'refund', 'login alert', 'payment failed', 'cash withdrawal', '交易驗證碼', '驗證碼 6125', '驗證碼：', '您的驗證碼', '登入成功', '優惠活動', '限時優惠', '抽獎', '付款失敗', '授權未成功', '退款成功', '退刷：100', '退貨', '已退款', '轉帳成功', '已轉帳',
  '扣繳', '繳款期限', '帳單提醒', '帳單已出帳', '存款通知', '提款成功', '安全碼是 1258', '動態密碼 12-34', '認證碼【12', 'CVV', 'security code', 'passcode', 'depositary', 'statement reminder'];
const shops = ['範例超市', '測試商店', 'Cedar Shop', '全聯福利中心', 'ＡＢＣ商店', '7-ELEVEN', '卡號 123456', '餐廳\n二店', 'x'.repeat(101), '咖啡 & 茶'];
const joins = ['，', '。', '、', ' ', '\n', ',', ';', '；', '，餘額 ', '，手續費 ', '，折合 ', ' 換算為 ', ' 約合 ', '，原幣 ', '，原幣金額：', ' equivalent to ', ' balance ', ' fee ', ' transaction fee ', ' original amount ', '，可用額度 ', '，回饋點數 '];
const when = ['2026/11/26 12:18', '11/26 12:18', '2026-11-26 12:18', '11月26日 12:18', '2026年11月26日 9:05', '26/11 12:18', '12:18', '2026/11/26', '111/26 12:189', '2026/11/26 24:18'];
const message = () => series(int(1, 5), () => pick([money, money, () => pick(verbs), () => pick(verbs), () => pick(shops), () => pick(when), () => noise(1, 3), () => (rnd() < 0.15 ? pick(stops) : '')])() + pick(joins)).join('');
const stamps = ['2026-11-26T04:20:00.000Z', '2026-11-26T12:20:00+08:00', '2026-11-26T04:25:00.001Z', '2026-11-26T04:25:00.000Z', '2026-11-19T04:20:00.000Z', '2026-11-19T04:19:59.999Z', '2026-11-25T23:59:59-11:30', '2026-11-26', '2026-11-31T12:18:00Z', '2026-11-26T04:20:00',
  '2026-11-26T04:20Z', '2026-11-26T04:20:00.1234Z', '2026-11-26T24:00:00Z', '2026-11-26T04:20:60Z', '2026-11-26t04:20:00z', '2026-11-26T04:20:00+24:00', '2026-11-26T04:20:00.5+00:00', ' 2026-11-26T04:20:00Z', '', null, 0];
const ids = [...notificationSources.map((s) => s.id), 'unknown', '', null, 5];
const usual = (list, odd = 0.1) => (rnd() < odd ? pick(list) : list[0]);
const notice = () => {
  const out = { sourceId: rnd() < 0.1 ? pick(ids) : pick(ids.slice(0, 5)), title: rnd() < 0.5 ? pick(verbs) + '通知' : message(), body: message(), receivedAt: usual(stamps, 0.25) };
  if (rnd() < 0.3) out.subtitle = message();
  return out;
};
const base = { sourceId: 'ctbc', title: '刷卡消費', body: 'NT$75', receivedAt: stamps[0] };
const odd = [null, 1, 'x', [], [base], {}, base, ...['sourceId', 'title', 'subtitle', 'body', 'receivedAt'].flatMap((k) => [null, 1, true, {}, []].map((v) => ({ ...base, [k]: v }))),
  ...notificationSources.map((s) => ({ ...base, sourceId: s.id })), ...stamps.map((receivedAt) => ({ ...base, receivedAt })),
  ...['title', 'subtitle', 'body'].flatMap((k) => [240, 241, 4000, 4001].flatMap((n) => ['消', '🌕'].map((c) => ({ ...base, [k]: c.repeat(c === '消' ? n : n / 2) })))),
  ...stops.flatMap((text) => ['', '刷卡'].map((v) => ({ ...base, title: '', body: v + text + ' NT$75 消費' }))), ...verbs.map((text) => ({ ...base, title: text, body: 'NT$75' }))];
save('notice-prepare', [...odd, ...series(6000, notice)].map((value) => ({ value, ...core.prepareNotificationInput(value, now) })));

const amounts = ['75', '1255.50', '1255.5', '1000', '12.34', '2000', '300', '9.99', '35.5', '8.50', '6.2', '88', '12000', '66', '5', '20', '0.5', '500', '42', '42.10', '100', '007', '0', '-5', '1,000', '1.234', ' 75 ', '1234567890', '', null, 75, undefined];
const codes = ['TWD', 'USD', 'JPY', 'EUR', 'CHF', 'AUD', 'CAD', 'SGD', 'HKD', 'KRW', 'CNY', 'GBP', 'twd', 'NTD', 'XXX', 'ABC', '', null, 1];
const times = ['2026-11-26T12:18:00+08:00', '2026-11-26T04:18:00Z', '2026-11-26T09:05:00+08:00', '2026-11-26T12:19:00+08:00', '2025-11-26T12:18:00+08:00', '2026-12-04T12:18:00+08:00', '2026-11-26 12:18', null, 5];
const wrap = [(s) => s, (s) => s, (s) => s, (s) => '```json\n' + s + '\n```', (s) => '```' + s + '```', (s) => ' ```JSON ' + s + ' ``` ', (s) => '```json' + s, (s) => s + ' x', () => '', () => '[]', () => '5', () => 'null', () => '{', () => '{"kind":"non_purchase"}', () => ' '.repeat(8193)];
const kinds = ['purchase', 'purchase', 'purchase', 'purchase', 'unknown', 'non_purchase', 'other', null, undefined];
const payloads = (content) => pick([...series(12, () => ({ choices: [{ message: { content } }] })), null, {}, { choices: [] }, { choices: null }, { choices: [null] }, { choices: [{}] }, { choices: [{ message: null }] }, { choices: [{ message: { content: 5 } }] }, [], 'x']);
const accepted = () => {
  for (;;) {
    const r = core.prepareNotificationInput({ ...notice(), sourceId: 'ctbc', receivedAt: stamps[0] }, now);
    if (r.status === 'ok') return r.notice;
  }
};
// 多數案例的金額、店名與時間和通知對得起來，再隨機換掉其中幾項。
const pairs = [['NT$75', '75', 'TWD'], ['ＮＴ＄１,２５５.５０', '1255.50', 'TWD'], ['NT$1,255.50', '1255.5', 'TWD'], ['USD12.34', '12.34', 'USD'], ['2,000 日圓', '2000', 'JPY'], ['CHF: 35.50', '35.5', 'CHF'], ['CHF：：35.50', '35.5', 'CHF'], ['A$8.50', '8.5', 'AUD'], ['XA$8.50', '8.5', 'AUD'],
  ['$75', '75', 'TWD'], ['300元', '300', 'TWD'], ['300元整', '300', 'TWD'], ['台幣 300', '300', 'TWD'], ['RMB66', '66', 'CNY'], ['金額 500 TWD', '500', 'TWD'], ['HK$ 88', '88', 'HKD'], ['₩12000', '12000', 'KRW'], ['100', '100', 'TWD'], ['EUR 0.50', '0.5', 'EUR'], ['12,34 USD', '34', 'USD']];
const moments = [['2026/11/26 12:18', '2026-11-26T12:18:00+08:00'], ['11/26 12:18', '2026-11-26T04:18:00Z'], ['11月26日 12:18', '2026-11-26T12:18:30.5+08:00'], ['2026年11月26日 9:05', '2026-11-26T09:05:00+08:00'], ['2026.11.26 09:05', '2026-11-26T01:05:00.000Z'], ['26/11 12:18', '2026-11-26T12:18:00+08:00']];
const spending = () => {
  const [[cost, amount, currency], [time, occurredAt], merchant] = [pick(pairs), pick(moments), pick(shops)];
  const body = pick([() => `${time} ${merchant} 刷卡消費 ${cost}`, () => `您於${time}在${merchant}消費${cost}`, () => `消費 ${cost}，${merchant}，${time}`]) () + pick(['', '', '。', () => pick(joins) + money(), () => pick(joins) + money() + pick(joins) + money()].map((v) => (typeof v === 'string' ? v : v())));
  const r = core.prepareNotificationInput({ ...base, title: pick(['刷卡消費', '付款通知', '']), body }, now);
  if (r.status !== 'ok') return null;
  const swap = (value, others, chance = 0.12) => (rnd() < chance ? pick(others) : value);
  const from = int(0, body.length);
  return { notice: r.notice, value: { kind: swap('purchase', kinds, 0.2), amount: swap(amount, amounts), currency: swap(currency, codes), merchant: swap(merchant, [...shops, body.slice(from, from + int(1, 12)), ' 範例超市 ', null, 3]),
    occurredAt: swap(occurredAt, times), timeEvidence: swap(time, [...when, ' 2026/11/26 12:18 ', 'x'.repeat(81), '', null]) } };
};
save('notice-completion', series(9000, () => {
  let sample = null;
  while (!sample) sample = rnd() < 0.8 ? spending() : { notice: accepted(), value: { kind: 'purchase', amount: pick(amounts), currency: pick(codes), merchant: pick(shops), occurredAt: pick(times), timeEvidence: pick(when) } };
  const content = (rnd() < 0.15 ? pick(wrap) : wrap[0])(JSON.stringify(sample.value));
  const payload = rnd() < 0.08 ? payloads(content) : { choices: [{ message: { content } }] };
  const timezone = rnd() < 0.8 ? 'Asia/Taipei' : pick(['Asia/Tokyo', 'UTC']);
  let out;
  try { out = core.parseNotificationCompletion(payload, sample.notice, timezone); } catch { out = null; } // 只看有沒有拒絕
  return { notice: sample.notice, payload, timezone, out };
}));
save('notice-messages', series(2000, () => { const n = accepted(); return { notice: n, out: core.notificationMessages(n, 'Asia/Taipei') }; }));

const roots = ['https://example.com', 'https://EXAMPLE.com:443', 'https://example.com:8443', 'http://example.com', 'https://127.0.0.1', 'https://8.8.8.8', 'https://u:p@example.com', 'https://localhost', 'https://例え.jp', 'example.com', '', ' https://example.com', 'https:example.com'];
const tails = ['', '/', '//', '/v1', '/v1/', '/v1//', '/chat/completions', '/chat/completions/', '/v1/chat/completions', '/v1/chat/completions///', '/Chat/Completions', '/a b', '/a|b^c', '/%2e%2e/x', '/a/../b/', '/台灣', '//x/', '/?a=1', '/#a', '/a?', '/a%3Fb', "/a'b", '/a;b=c,d:e@f', '\\v1\\'];
const plain = (fn) => { const r = attempt(fn); return r.error ? { error: r.error } : r; };
const targets = [null, 1, {}, [], ...cross(roots, tails).map((v) => v.join('')), ...series(2000, () => pick(roots) + series(int(0, 3), () => pick(tails)).join(''))];
save('notice-endpoint', targets.map((value) => ({ value, ...plain(() => normalizeNotificationEndpoint(value)) })));

__setNowMs(Date.parse('2026-10-07T02:00:00.000Z'));
const labels = ['應付', '實付', '總計', '合計', '總額', 'Total Due', 'total  due', 'AMOUNT\u3000DUE', 'Total', 'subtotal', 'Subtotal', 'Amount', '小計', '日期', '交易時間', '時間', 'Date', 'update', 'date1', '店家', '商店', '店名', '商家', 'Merchant', 'STORE', 'restore', 'totally', '1total', 'ſtore'];
const values = [() => digits(1, 13), () => pick(['1,234', '1,23', '12,345,678.90', '0', '-5', '$ 320', 'NT$1,234', '¥1,200', '12.345', '12.3456', '1.', '🌕5', '🌕🌕🌕5', 'TWD 320', '320元整啊啊', '１２３', '1e5', '+5', '999999999999', '1000000000000', '1000000000001']),
  () => pick(['2026-10-05', '2026/10/5', '20261005', '113/10/05', '1130102', '1131302', '1230102', '103.1.2', '2026-02-30', '2026-13-01', '1899-01-01', '3000-01-01', '今天', '昨天', '今日', '昨日', '12:34:56', '9:05', '2026-10-05T12:00', '20261399', '099/01/02', '199-12-31', '000/01/02', '001/01/02', '12026-10-05']),
  () => pick(['全聯福利中心', 'Starbucks  Coffee', 'x', '統一超商', 'Café 中', '---', '%%%', '咖啡 45', 'A'.repeat(120), '🌕'.repeat(50), 'USD', 'usd', 'XUSD', 'NT$', '$NT', '円', 'HKD']), () => ''];
const line = () => some(labels, 0, 1) + pick(['', ' ', ':', '：', ' = ', '\u3000', ': : ']) + series(int(0, 2), () => pick(values)()).join(pick([' ', '', ', ']));
const receipt = () => series(int(0, 6), line).join(pick(['\n', '\r\n', '\r', '\n\n']));
const field = () => pick([() => pick(values)(), () => line(), () => null, () => 350, () => 12.345, () => -1, () => 1e21, () => true, () => ['5'], () => ({}), () => ''])();
save('receipt-parse', [
  { raw: null }, { raw: { text: '' } }, { raw: {} }, { raw: { text: null, fields: {} } }, ...series(7000, () => {
    const raw = { text: receipt() };
    if (rnd() < 0.35) raw.fields = Object.fromEntries(['amount', 'date', 'merchant', 'currency'].filter(() => rnd() < 0.5).map((k) => [k, field()]));
    return { raw, timezone: pick(['Asia/Taipei', 'America/Los_Angeles']) };
  }),
].map(({ raw, timezone = 'Asia/Taipei' }) => {
  const out = ocr.parseReceiptOcrResult(raw, { timezone, defaultCurrency: null });
  // 店名截到第 80 個字時，Node 可能留下半個表情符號。Go 保留完整字元，和對帳摘要的規則相同。
  if (out.draft.merchant) out.draft.merchant = out.draft.merchant.replace(/[\ud800-\udbff]$/, '');
  return { raw, timezone, out };
}));

const pieces = ['AAAA', 'QUJD', 'QQ==', 'QUI=', 'QR==', '=', '==', 'A', 'AA', 'A-_A', ' ', '\n', 'é', '+/+/'];
save('receipt-upload', series(3000, () => {
  const data = pick([() => some(pieces, 0, 6), () => 'QUJD'.repeat(int(1, 8)), () => pick([null, 5, '', {}])])();
  const type = pick(['image/png', ' Image/PNG ', '', ' ', null, 5, 'text/plain', undefined]);
  const [longest, most] = [pick([8, 16, 40]), pick([3, 9, 40])];
  const got = decodeReceiptOcrUpload(data, type, longest, most);
  return { data, type, longest, most, out: got.ok ? { mimeType: got.mimeType, image: got.image.toString('base64') } : { status: got.status, error: got.error } };
}));
