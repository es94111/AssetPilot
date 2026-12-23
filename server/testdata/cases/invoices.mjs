// 發票存摺回傳內容的整理：日期與時區、金額寫法、品項折扣，以及整頁拒絕的條件。
import { attempt, cross, int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const { normalizeInvoicePage } = await lib('invosProvider');

const good = { invoice_number: 'AB00000042', invoice_datetime: '2026-11-05 14:00:00 +0800', price: '120.00', currency: 'TWD', seller: { name: '測試店家' } };
const paging = { current_page: 1, total_pages: 1, total_count: 1 };
const run = (root, page = 1) => ({ root, page, ...attempt(() => normalizeInvoicePage(root, page)) });
const one = (fields) => run({ invoices: [{ ...good, ...fields }], paging });

// 日期：分隔符號、時刻、秒、時區的所有組合，加上跨日與不存在的日期。
const days = ['2026-11-05', '2026/11/05', '2026-11/05', '2026-02-29', '2024-02-29', '2026-13-01', '0099-01-01', '2026-12-31'];
const times = ['', ' 14:00', 'T14:00', ' 23:59:59', 'T00:00:00', 't16:00:00.123', ' 24:00:00', ' 14:60', ' 9:00', '  14:00:00', ' 15:59:59.999999'];
const zones = ['', 'Z', 'z', ' Z', '+08:00', ' +0800', '+0800', ' +08:00', '-0500', ' -11:30', '+14:00', '+99:59', '+08:60', ' +08', '  +0800'];
const dates = cross(days, times, zones).flatMap(([day, time, zone], i) => {
  const text = day + time + zone;
  return i % 2 ? [one({ invoice_datetime: text })] : [one({ invoice_datetime: undefined, issued_at: text })];
});
const odd = ['', ' ', null, 20261105, '2026-11-05'.padEnd(80, 'x'), '2026-11-05'.padEnd(61, '0'), ' 2026-11-05 ', '2026-11-05\n', '昨天', '2026-11-05 下午', true, {}, []];
const fallback = cross(odd, [undefined, '2026-01-02', '2026/01/02 08:00:00+00:00', 'bad'], ['issued_at', 'issuedAt', 'invoice_date', 'date', 'invDate'])
  .map(([text, other, key]) => one({ invoice_datetime: text, [key]: other }));

// 金額與品項。
const amounts = ['0', '-0', '00012.50', '120', 120, 0, 12.5, 1e-7, 1e21, '1e2', '+5', ' 7 ', '1.123456789', '9007199254740991', '9007199254740992', 9007199254740991, '-3', -3.25, '1234567890123456.12345678', '-1234567890123456.12345678',
  '0.00000001', '12345678901234567', '', null, undefined, true, '1,000', '.5', '5.', '１２'];
const totals = cross(['price', 'total_amount', 'totalAmount', 'amount', 'total'], amounts, [undefined, '80', 'bad'])
  .map(([key, value, payment]) => one({ price: undefined, [key]: value, payment: { total: payment } }));

const names = ['食材', '紙巾', ' 折扣 ', '', '🌕'.repeat(101), 'x'.repeat(250), 42, null, '優惠'];
const ids = ['a', 'b', 'c', ' a ', '', undefined, 1, '1'];
const amount = () => rnd() < 0.5 ? pick(amounts) : pick([int(-50, 500), (rnd() * 300 - 40).toFixed(int(0, 8)), String(int(1, 200))]);
const line = () => {
  if (rnd() < 0.02) return pick([null, 'x', 5, [], {}]);
  const row = { [pick(['name', 'item_name', 'description'])]: pick(names), [pick(['id', 'item_id', 'sequence'])]: pick(ids) };
  if (rnd() < 0.8) row[pick(['total_price', 'subtotal', 'amount', 'total'])] = amount();
  if (rnd() < 0.6) row[pick(['quantity', 'qty'])] = amount();
  if (rnd() < 0.6) row[pick(['unit_price', 'unitPrice', 'price'])] = amount();
  if (rnd() < 0.4) row[pick(['applies_to_item_id', 'discount_for_item_id'])] = pick(ids);
  return row;
};
const items = series(3500, () => one({ [pick(['items', 'details', 'line_items'])]: series(int(0, 5), line) }));

// 其他欄位與別名。
const fields = [
  ...cross(['TWD', 'twd', ' NTD ', 'USD', '', null, 5, 'TWDOLLARS'], ['currency', 'currency_code']).map(([v, k]) => one({ currency: undefined, [k]: v })),
  ...cross(['ab00000042', ' AB00000042 ', 'AB0000004', 'A100000042', 'ＡＢ00000042', '', null, 12345678, 'ßB00000042'], ['invoice_number', 'invoiceNumber', 'number', 'invNum'])
    .map(([v, k]) => one({ invoice_number: undefined, [k]: v })),
  ...cross([undefined, null, 'x', {}, { name: '', tax_id: 0 }, { name: null, id: '9' }, { name: ' 店 ', identifier: '1'.repeat(40) }],
    ['seller_name', 'sellerName', 'merchant'], ['seller_id', 'sellerIdentifier']).map(([seller, n, i]) => one({ seller, [n]: '別名', [i]: 87654321 })),
  ...[null, 'x', {}, 0, series(1000, () => ({ name: 'a' })), series(1001, () => ({ name: 'a' }))].map((v) => one({ items: v })),
  ...[null, 'x', 5, [], [good]].map((v) => run({ invoices: [v], paging })),
];

// 外層結構與分頁。
const shapes = [
  { invoices: [good] }, { items: [good] }, { records: [good] }, { data: { invoices: [good] } }, { data: { items: [good], paging } },
  { result: { records: [good] } }, { data: [good] }, { result: [good] }, { data: null, result: { invoices: [good] } }, { invoices: {} }, { data: 'x' }, {},
  { invoices: [] }, { invoices: [good, good, { ...good, currency: 'USD' }] }, { invoices: null, items: [good] }, null, [], 'x', 5,
];
const pagings = [
  paging, undefined, null, {}, { current_page: '1', total_pages: '1', total_count: '1' }, { current_page: 1, total_pages: 0, total_count: 0 },
  { current_page: 1, total_pages: 0, total_count: 1 }, { current_page: 2, total_pages: 2, total_count: 3 }, { current_page: 2, total_pages: 1, total_count: 1 },
  { current_page: 1, total_pages: 501, total_count: 1 }, { current_page: 1, total_pages: 500, total_count: 10000 }, { current_page: 1, total_pages: 1, total_count: 10001 },
  { current_page: 1, total_pages: 1.5, total_count: 1 }, { current_page: 1, total_pages: -1, total_count: 1 }, { current_page: 1, total_pages: null, total_count: null },
];
const pages = cross(shapes, pagings, [1, 2]).map(([shape, value, page]) =>
  run(shape && typeof shape === 'object' && !Array.isArray(shape) && value !== undefined ? { ...shape, paging: value } : shape, page));

save('invoice-provider', [...dates, ...fallback, ...totals, ...items, ...fields, ...pages]);
