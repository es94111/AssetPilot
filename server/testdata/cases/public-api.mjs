// 公開 API 的交易格式與清單游標（lib/v1Transactions.ts）。
import { int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const { serializeV1Transaction, encodeV1TransactionCursor, decodeV1TransactionCursor } = await lib('v1Transactions');

const ids = ['a1', '0123456789abcdef', '帳🌕', 'a"b\\c', '<&>', '\u2028', 'x\ty\n', '\u0001\u007f', ' ', 'null'];
const dates = ['2026-12-23', '2024-02-29', '1999-01-01', '0001-01-01', '9999-12-31', '', null];
const amounts = [null, 0, 1, 12.34, 0.1, 1e-7, 1e21, 123456789.99, 300];
const flags = [null, 0, 1, 2];
const row = () => ({
  id: pick(ids), type: pick(['income', 'expense']), amount: pick(amounts), currency: pick([null, '', 'TWD', 'USD']),
  original_amount: pick(amounts), twd_amount: pick(amounts), date: pick(dates), category_id: pick([null, '', 'c1']),
  account_id: pick([null, '', 'acc']), note: pick([null, '', '備註', '100%_\\']), exclude_from_stats: pick(flags),
  created_at: pick([null, 0, 1, 1798761600000, 2 ** 53 - 1]), updated_at: pick([null, 0, 1798761600001]),
});
save('v1-transaction', series(2000, () => {
  const input = row();
  return { row: input, out: serializeV1Transaction(input), cursor: encodeV1TransactionCursor(input) };
}));

const b64 = (text) => Buffer.from(text, 'utf8').toString('base64url');
const good = { date: '2026-12-23', createdAt: 5, id: 'a' };
const raws = [
  '', ' ', '!!!', 'a', 'ab', 'a+b/', 'e30=', 'e30', 'x'.repeat(512), 'x'.repeat(513), ...['not json', 'null', '[]', '1', '"a"', '{}', '\ufeff' + JSON.stringify(good),
    ' ' + JSON.stringify(good) + '\n', '{"date":"2026-12-23","createdAt":5,"id":"a","id":"b"}', '{"date":"2026-12-23","createdAt":1e3,"id":"a"}',
    '{"date":"2026-12-23","createdAt":-0,"id":"a"}', '{"date":"2026-12-23","createdAt":1e400,"id":"a"}', '{"date":"2026-12-23","createdAt":5.0,"id":"a"}',
    '{"date":"2026-12-23","createdAt":5,"id":"a"}x', '{"Date":"2026-12-23","createdAt":5,"id":"a"}'].map(b64),
  // 內容本身可以解碼，只是編碼多了一個字、尾端的位元不是 0，或超過 512 個字。
  ...series(6, (i) => b64(JSON.stringify({ ...good, id: 'a'.repeat(i + 1) })) + 'A'),
  ...series(6, (i) => b64(JSON.stringify({ ...good, id: 'a'.repeat(i + 1) })).slice(0, -1) + 'Z'),
  ...[127, 128, 129, 400].flatMap((n) => [b64(JSON.stringify({ ...good, id: 'a'.repeat(n) })), b64(JSON.stringify({ ...good, id: '月'.repeat(n) }))]),
];
const values = {
  date: ['2026-12-23', '2026-02-29', '2024-02-29', '2026-13-01', '2026-1-1', '', null, 5, '2026-12-23 '],
  createdAt: [0, 1, 1798761600000, 2 ** 53 - 1, 2 ** 53, -1, 1.5, '5', null, true],
  id: [...ids, '', null, 5, ['a']],
};
save('v1-cursor', series(3000, (i) => {
  let raw = raws[i];
  if (raw === undefined) {
    const payload = Object.fromEntries(Object.entries(values).map(([k, list]) => [k, rnd() < 0.6 ? list[0] : pick(list)]));
    if (rnd() < 0.1) delete payload[pick(['date', 'createdAt', 'id'])];
    if (rnd() < 0.1) payload.extra = 1;
    raw = b64(JSON.stringify(payload));
    if (rnd() < 0.1) raw = raw.slice(0, int(0, raw.length));
  }
  return { raw, out: decodeV1TransactionCursor(raw) };
}));
