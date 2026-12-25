import assert from 'node:assert/strict';
import test from 'node:test';
import { checkGroups, failures, settleFees, settleVersions, summarize } from './go-station.mjs';
import { settleCloses, settleRecurring } from './intended.mjs';
import { compareIssued, readIssued } from './issued.mjs';

const uuid = (n) => '00000000-0000-4000-8000-' + String(n).padStart(12, '0');
const id = (n) => uuid(n).replaceAll('-', '');
const names = ['新增交易', '修改交易'];
const compare = (a, b, x, y) => compareIssued(a, b, readIssued(x.join('\n')), readIssued(y.join('\n')), (i) => names[i] ?? '啟動時');

const column = (column_name, key_order = null) => ({ column_name, key_order });
function tables(transactions, audit) {
  return new Map([
    ['public.transactions', { columns: [column('id', 0), column('amount'), column('note'), column('linked_id')],
      rows: transactions.map(([key, amount, note = '', linked = '']) => ({ id: key, amount, note, linked_id: linked })) }],
    ['public.audit', { columns: [column('id', 0), column('action'), column('target')],
      rows: audit.map(([key, action, target]) => ({ id: key, action, target })) }],
  ]);
}

test('Go 產生識別碼的順序與數量可以和 Node 不同', () => {
  // Node：先交易、後稽核，另外用掉一個沒有寫進資料庫的識別碼。
  const left = tables([[id(1), '100'], [id(2), '200']], [[id(3), 'create', uuid(1)], [id(4), 'create', uuid(2)]]);
  const right = tables([[id(14), '100'], [id(12), '200']], [[id(13), 'create', uuid(14)], [id(11), 'create', uuid(12)]]);
  assert.deepEqual(compare(left, right, ['#0', uuid(9), ...[1, 2, 3, 4].map(uuid)], ['#0', ...[11, 12, 13, 14].map(uuid)]), []);
});

test('指出哪個欄位不同、出自哪個請求，不連帶列出引用它的資料表，也不印出值', () => {
  const left = tables([[id(1), '100', '私人備註']], [[id(2), 'create', id(1)]]);
  const right = tables([[id(11), '101', null]], [[id(12), 'create', id(11)]]);
  const errors = compare(left, right, ['#0', uuid(1), uuid(2)], ['#0', uuid(11), uuid(12)]);
  assert.deepEqual(errors, [
    'public.transactions.amount：1 列不同（兩站都是一般值，內容不同），出自 新增交易',
    'public.transactions.note：1 列不同（Node=一般值 Go=NULL），出自 新增交易',
  ]);
});

test('稽核指到同一個請求建立的另一筆資料時，要說是稽核錯，不是交易錯', () => {
  const left = tables([[id(1), '100'], [id(2), '200']], [[id(3), 'delete', id(1)]]);
  const right = tables([[id(11), '100'], [id(12), '200']], [[id(13), 'delete', id(12)]]);
  assert.deepEqual(compare(left, right, ['#0', ...[1, 2, 3].map(uuid)], ['#0', ...[11, 12, 13].map(uuid)]),
    ['public.audit.target：1 列不同（兩站都是含識別碼的值，內容不同），出自 新增交易']);
});

test('少寫、多寫一列都能指出是哪個請求', () => {
  const left = tables([[id(1), '100']], [[id(2), 'create', id(1)], [id(3), 'update', id(1)]]);
  const right = tables([[id(11), '100']], [[id(12), 'create', id(11)]]);
  const a = ['#0', uuid(1), uuid(2), '#1', uuid(3)];
  const b = ['#0', uuid(11), uuid(12), '#1'];
  assert.deepEqual(compare(left, right, a, b), ['public.audit：Go 少 1 列，出自 修改交易']);
  assert.deepEqual(compare(right, left, b, a), ['public.audit：Go 多 1 列，出自 修改交易']);
});

test('資料相同但在別的請求才寫入，也算差異', () => {
  const left = tables([[id(1), '100']], []);
  const right = tables([[id(11), '100']], []);
  assert.deepEqual(compare(left, right, ['#0', uuid(1)], ['#0', '#1', uuid(11)]),
    ['public.transactions.id：識別碼的產生時機不同，Node 在 新增交易 產生，Go 站在 修改交易 產生']);
});

test('兩筆內容完全相同、互相連結的轉帳可以配對，連錯就要發現', () => {
  const pair = (a, b, c, d) => tables([[a, '5', '', b], [b, '5', '', a], [c, '5', '', d], [d, '5', '', c]], []);
  const log = (from) => ['#0', ...[0, 1, 2, 3].map((n) => uuid(from + n))];
  assert.deepEqual(compare(pair(id(1), id(2), id(3), id(4)), pair(id(11), id(13), id(12), id(14)), log(1), log(11)), []);
  const wrong = tables([[id(11), '5', '', id(12)], [id(12), '5', '', id(11)], [id(13), '5', '', id(14)], [id(14), '5', '', id(14)]], []);
  assert.deepEqual(compare(pair(id(1), id(2), id(3), id(4)), wrong, log(1), log(11)),
    ['public.transactions.linked_id：1 列不同（兩站都是含識別碼的值，內容不同），出自 新增交易']);
});

test('沒有回報過的識別碼、連字號寫法不同，都不能當成相同', () => {
  const left = tables([[id(1), '100']], []);
  for (const [key, log] of [[id(11), []], [uuid(11), [uuid(11)]]]) {
    assert.ok(compare(left, tables([[key, '100']], []), ['#0', uuid(1)], ['#0', ...log]).length, key);
  }
  assert.throws(() => readIssued('unknown'), /Invalid/);
  assert.throws(() => readIssued([uuid(1), uuid(1)].join('\n')), /duplicate/);
});

test('只還原手續費比主交易晚的那一毫秒', () => {
  const settle = (fee, linked = 'main', flag = '1') => {
    const rows = [
      { id: 'main', linked_id: 'fee', is_fx_fee: '0', created_at: '1000', updated_at: '1000' },
      { id: 'fee', linked_id: linked, is_fx_fee: flag, created_at: String(fee), updated_at: String(fee) },
      { id: 'edited', linked_id: linked, is_fx_fee: flag, created_at: String(fee), updated_at: '5000' },
    ];
    settleFees(new Map([['public.transactions', { rows }]]));
    return rows.map((row) => row.created_at + '/' + row.updated_at);
  };
  assert.deepEqual(settle(1001), ['1000/1000', '1000/1000', '1000/5000']);
  for (const kept of [[1002], [999], [1001, 'gone'], [1001, 'main', '0']]) {
    assert.deepEqual(settle(...kept), ['1000/1000', `${kept[0]}/${kept[0]}`, `${kept[0]}/5000`]);
  }
  settleFees(new Map());
});

test('版本只多前進幾毫秒時還原，其他時間差仍算差異', () => {
  const settle = (name, updated) => {
    const rows = [{ updated_at: updated }];
    settleVersions([new Map([['public.' + name, { rows }]]), new Map()], 1000);
    return rows[0].updated_at;
  };
  for (const name of ['accounts', 'transactions', 'user_settings', 'recurring', 'budgets', 'savings_goals', 'repayment_plans']) {
    assert.deepEqual(['1000', '1001', '1050', '1051', '999', null].map((v) => settle(name, v)), ['1000', '1000', '1000', '1051', '999', null]);
  }
  assert.equal(settle('stocks', '1001'), '1001');
});

test('外幣固定收支的小數只還原剛好由它入帳的，其他金額不動', () => {
  const settle = (currency, amount, original, source = 'r') => {
    const rule = { id: 'r', currency, amount, fx_rate: '31' };
    const posted = { source_recurring_id: source, original_amount: original };
    settleRecurring(new Map([['public.recurring', { rows: [rule] }], ['public.transactions', { rows: [posted] }]]));
    return [rule.amount, posted.original_amount];
  };
  assert.deepEqual(settle('USD', '309.69', '9.99'), ['310', '10']);
  assert.deepEqual(settle('USD', '309.69', '9.98'), ['310', '9.98']);
  assert.deepEqual(settle('USD', '309.69', '9.99', 'other'), ['310', '9.99']);
  assert.deepEqual(settle('USD', '310', '9.99'), ['310', '9.99']);
  assert.deepEqual(settle('TWD', '309.69', '9.99'), ['309.69', '9.99']);
  settleRecurring(new Map());
});

test('只拿掉月底沒有持股的收盤價', () => {
  const tables = new Map([
    ['public.stock_month_close_prices', { rows: ['2026-01', '2026-02', '2026-03'].map((year_month) => ({ symbol: '2330', year_month })) }],
    ['public.stocks', { rows: [{ id: 's', symbol: '2330' }] }],
    ['public.stock_transactions', { rows: [{ stock_id: 's', type: 'buy', shares: '5', date: '2026-02-28' }, { stock_id: 's', type: 'sell', shares: '5', date: '2026-03-01' }] }],
  ]);
  settleCloses(tables);
  assert.deepEqual(tables.get('public.stock_month_close_prices').rows.map((row) => row.year_month), ['2026-02']);
  settleCloses(new Map());
});

test('資料表結構不同要指出來', () => {
  const right = tables([], []);
  right.get('public.audit').columns[1].type = 'bigint';
  assert.deepEqual(compare(tables([], []), right, [], []), ['public.audit：結構不同']);
});

test('--go 只接受群組名稱，none 與 all 不能和其他群組並用', () => {
  for (const good of ['none', 'all', 'public,retired', 'parity-demo']) checkGroups(good);
  for (const bad of ['', ' ', 'a,', 'none,public', 'public,all', 'Public', 'a;b']) assert.throws(() => checkGroups(bad), /--go/);
});

test('指定的群組沒有落在 Go 時失敗，並列出各操作的請求數', () => {
  const lines = [];
  const print = (line) => lines.push(line);
  const parts = [{ go: { 'tags GET /api/tags': 2 }, forwarded: 5, entry: 0 }, { go: { 'tags GET /api/tags': 1 }, forwarded: 1, entry: 2 }];
  assert.equal(summarize('tags', parts, print), null);
  assert.deepEqual(lines, ['合計：Go 處理 3 個請求、轉送 6 個、入口檢查直接回應 2 個', '  tags GET /api/tags：3']);
  assert.equal(summarize('all', parts, print), null);
  assert.match(summarize('tags,accounts', parts, print), /Go 的 accounts 群組/);
  assert.match(summarize('all', [{ go: {}, forwarded: 5, entry: 1 }], print), /沒有任何請求/);
  assert.match(summarize('none', parts, print), /全部轉送/);
  assert.equal(summarize('none', [{ go: {}, forwarded: 5, entry: 0 }], print), null);
});

test('印出 Go 的錯誤紀錄時遮住權杖和電子郵件', () => {
  const secret = 'ap_api_' + 'a'.repeat(43);
  const log = [
    JSON.stringify({ level: 'INFO', msg: '伺服器已啟動' }),
    JSON.stringify({ level: 'ERROR', msg: '請求處理失敗', method: 'POST', path: '/api/tags', err: `column "color" 錯誤 ${secret} owner@example.test` }),
    'panic: runtime error', '',
  ].join('\n');
  assert.deepEqual(failures(log), ['請求處理失敗 POST /api/tags column "color" 錯誤 [遮蔽] [email]', 'panic: runtime error']);
  assert.equal(failures(Array(13).fill('x').join('\n')).at(-1), '還有 3 筆錯誤');
});
