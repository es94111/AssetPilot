import assert from 'node:assert/strict';
import { test } from 'node:test';
import { checkRows, failedCsv, readNumber, replyWithFileRows, sendable, validDate, withFileRows, type Known } from '../../components/features/data-transfer/importing/check';
import { guessMapping, guessModule, mapRows, missingFields, type Mapping } from '../../components/features/data-transfer/importing/mapping';
import { MODULES, moduleOf } from '../../components/features/data-transfer/importing/modules';
import { parseCsv, readCsv } from '../../lib/csvRows';

const none: Known = { accounts: [], categories: [], transactions: [] };
const plan = (text: string, known = none, change: Record<string, string> = {}) => {
  const rows = parseCsv(text);
  const module = moduleOf(guessModule(Object.keys(rows[0])));
  const mapping: Mapping = { ...guessMapping(module, Object.keys(rows[0])), ...change };
  const sent = mapRows(module, rows, mapping);
  return { module, mapping, rows, sent, checked: checkRows(module, sent, known) };
};

test('自己匯出的欄名會認出是哪一種資料，內容一字不改', () => {
  for (const module of MODULES) {
    const headers = module.fields.map((field) => field.names[0]);
    assert.equal(guessModule(headers), module.key);
    const mapping = guessMapping(module, headers);
    assert.deepEqual(missingFields(module, mapping), []);
    const row = Object.fromEntries([...headers.map((header) => [header, 'x']), ['交易 ID', '7']]);
    assert.deepEqual(mapRows(module, [row], mapping), [row]);
  }
});

test('別的 App 的欄名會猜，猜不到類型時可以整份當成支出', () => {
  const { mapping, sent, module } = plan('Date,Amount,Memo\n2026/1/2,120,午餐\n', none, { type: '=支出' });
  assert.deepEqual([mapping.date, mapping.amount, mapping.note], ['Date', 'Amount', 'Memo']);
  assert.deepEqual(missingFields(module, { ...mapping, type: '' }).map((field) => field.key), ['type']);
  assert.deepEqual([sent[0]['日期'], sent[0]['金額'], sent[0]['備註'], sent[0]['類型']], ['2026/1/2', '120', '午餐', '支出']);
});

test('兩欄對調時不會互相蓋掉', () => {
  const [row] = plan('日期,類型,金額,備註,帳戶\n2026-01-02,支出,1,錢包,午餐\n', none, { note: '帳戶', account: '備註' }).sent;
  assert.deepEqual([row['備註'], row['帳戶']], ['午餐', '錢包']);
});

test('會新增、會略過、有問題的分開算，重複的看筆數', () => {
  const known: Known = {
    accounts: [{ id: 'a', name: '錢包' }], categories: [{ id: 'c', name: '午餐', type: 'expense' }],
    transactions: [{ date: '2026-01-02', type: 'expense', amount: '5.00', accountId: 'a', categoryId: 'c', note: '便當', currency: 'TWD' }],
  };
  const row = '2026/1/2,支出,5,飲食 > 午餐,錢包,便當\n';
  const { checked } = plan(`日期,類型,金額,分類,帳戶,備註\n${row}${row}2026-01-03,支出,7,新分類,新帳戶,\n2026-02-30,支出,7,,,\n2026-01-03,支出,"1,23",,,\n2026-01-03,別的,7,,,\n`, known);
  assert.deepEqual([checked.fresh, checked.skipped], [2, 1]);
  assert.deepEqual(checked.problems, [{ row: 5, problem: 'date' }, { row: 6, problem: 'amount' }, { row: 7, problem: 'type' }]);
  assert.deepEqual([checked.accounts, checked.categories], [['新帳戶'], ['新分類']]);
});

test('帳戶與分類：同名略過，找不到上層要說', () => {
  assert.deepEqual(plan('帳戶名稱,結帳日\n錢包,\n新的,5\n新的,5\n卡,32\n', { ...none, accounts: [{ id: 'a', name: '錢包' }] }).checked, { fresh: 1, skipped: 2, problems: [{ row: 5, problem: 'day' }], accounts: [], categories: [] });
  const { checked } = plan('類型,分類名稱,上層分類\n支出,早餐,飲食\n支出,飲食,\n支出,油錢,車\n', none);
  assert.deepEqual([checked.fresh, checked.problems], [2, [{ row: 4, problem: 'parent' }]]);
});

test('股票的千分位逗號會拿掉，位置不對的不猜', () => {
  const { module, sent } = plan('日期,股票代號,類型,股數,成交價\n2026-01-02,2330,買進,"1,000",980\n2026-01-02,2330,買進,"1,00",980\n');
  assert.equal(module.key, 'stockTransactions');
  assert.deepEqual(sent.map((row) => row['股數']), ['1000', '1,00']);
});

test('沒成功的列保留原本的內容，加上原因，再下載一次也不會多一欄', () => {
  const csv = readCsv('日期,備註,錯誤原因\n壞,"a,b",舊的\n好,,\n');
  assert.equal(failedCsv(csv, [{ row: 2, reason: '日期不對' }], '錯誤原因'), '\ufeff日期,備註,錯誤原因\r\n壞,"a,b",日期不對\r\n');
});

test('數字與日期', () => {
  assert.deepEqual([readNumber(''), readNumber('1,234.5'), readNumber('-3')], [null, 1234.5, -3]);
  assert.ok(Number.isNaN(readNumber('12,34')));
  assert.deepEqual(['20260102', '2026/1/2', '2026-02-30', '1/2/2026'].map(validDate), ['2026-01-02', '2026-01-02', '', '']);
});

test('五千筆算得完，不會越來越慢', () => {
  const text = `日期,類型,金額,備註\n${Array.from({ length: 5000 }, (_, i) => `2026-01-02,支出,${i + 1},第 ${i} 筆`).join('\n')}`;
  const started = performance.now();
  assert.equal(plan(text).checked.fresh, 5000);
  assert.ok(performance.now() - started < 5000);
});

test('格子錯開的列不送出，列號仍然是檔案裡的，三個數字加起來等於全部', () => {
  const csv = readCsv('日期,類型,金額,備註\n\n2026-01-02,支出,5,全聯,內湖\n2026-01-03,支出,60,"上\n下"\n壞,支出,70,午餐\n2026-01-05,支出,80\n');
  assert.deepEqual([csv.extra, csv.short, csv.broken], [[3], [6], 0]); // 空白列也算一列，一格裡換行不算
  const { rows, fileRows } = sendable(csv);
  assert.deepEqual(fileRows, [4, 5, 6]);
  const checked = withFileRows(checkRows(moduleOf('transactions'), rows, none), fileRows, csv.extra);
  assert.deepEqual([checked.fresh, checked.problems], [2, [{ row: 3, problem: 'extra' }, { row: 5, problem: 'date' }]]);
  const reply = replyWithFileRows({ imported: 2, skipped: 1, errors: [{ row: 3, reason: '日期不對' }], warnings: [] }, fileRows, csv.extra, '錯開');
  assert.deepEqual([reply.skipped, reply.errors], [2, [{ row: 3, reason: '錯開' }, { row: 5, reason: '日期不對' }]]);
  // 下載回去的那一列每一格都在，原因放在最後。
  assert.equal(failedCsv(csv, reply.errors, '錯誤原因'), '\ufeff日期,類型,金額,備註,,錯誤原因\r\n2026-01-02,支出,5,全聯,內湖,錯開\r\n壞,支出,70,午餐,,日期不對\r\n');
  // 沒有改就再匯入一次，仍然認得出是錯開的。
  assert.deepEqual(readCsv('日期,備註,,錯誤原因\n1,全聯,內湖,錯開\n2,午餐,,日期不對\n').extra, [2]);
});
