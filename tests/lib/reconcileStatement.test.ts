import assert from 'node:assert/strict';
import { test } from 'node:test';
import { exact, statementCurrency, wholeTwd } from '../../components/features/reconciliation/currency';
import { bodySize, countOfx, MAX_BODY, megabytes } from '../../components/features/reconciliation/limits';
import { culprit, effect, isFixed, splitByPeriod, summarize, type DiffItem } from '../../components/features/reconciliation/gap';
import { checkSettings, fitProfile, guessSettings, headersOf, knownProfile, originalLine, prepare, readAmount, readDate, readStatement, splitRows, toProfile } from '../../components/features/reconciliation/statement';

const read = (text: string, card = false) => {
  const settings = guessSettings(text, card);
  const rows = splitRows(text, settings.delimiter);
  const read = readStatement(rows, settings);
  return { settings, rows, read, issue: checkSettings(settings, headersOf(rows, settings)), ready: () => prepare(text, rows, settings, read) };
};
const short = (rows: { date: string; amount: number; description: string }[]) => rows.map((row) => [row.date, row.amount, row.description]);

test('常見的銀行明細：前面有說明列、支出和存入分開', () => {
  const text = '戶名：王小明\n帳號,123-456\n交易日期,摘要,支出金額,存入金額,帳戶餘額\n2026/12/01,薪資,,"52,000","60,000"\n2026/12/03,ATM 提款,"3,000",,"57,000"\n';
  const { settings, read: rows, issue, ready } = read(text);
  assert.equal(issue, null);
  assert.equal(settings.skipRows, 2);
  assert.deepEqual([settings.columns.date, settings.columns.debit, settings.columns.credit, settings.columns.amount], ['交易日期', '支出金額', '存入金額', '']);
  assert.deepEqual(short(rows), [['2026-12-01', 52000, '薪資'], ['2026-12-03', -3000, 'ATM 提款']]);
  assert.equal(rows[0].line, 4);
  assert.equal(ready().content, text); // 伺服器本來就讀得懂，原封不動
});

test('分號、Tab 都認得，信用卡的正數是消費', () => {
  for (const delimiter of [';', '\t']) {
    const { settings, read: rows } = read(['消費日', '消費明細', '新臺幣金額'].join(delimiter) + '\n' + ['2026/12/05', '全聯', '185'].join(delimiter) + '\n' + ['2026/12/06', '退款', '-60'].join(delimiter));
    assert.equal(settings.delimiter, delimiter);
    assert.equal(settings.amountSign, 'credit_card');
    assert.deepEqual(short(rows), [['2026-12-05', -185, '全聯'], ['2026-12-06', 60, '退款']]);
  }
  assert.equal(read('日期,金額\n2026/12/05,185\n', true).settings.amountSign, 'credit_card');
  assert.equal(read('日期,金額\n2026/12/05,185\n').settings.amountSign, 'signed');
});

test('民國年會換成西元再送出，列數不變', () => {
  const text = '日期,摘要,金額\n115/12/24,早餐,-65\n';
  const { read: rows, ready } = read(text);
  assert.deepEqual(short(rows), [['2026-12-24', -65, '早餐']]);
  const { content, profile, lines } = ready();
  assert.equal(content, '"日期","摘要","金額"\n"2026-12-24","早餐","-65"');
  assert.deepEqual([profile.skipRows, profile.hasHeader, profile.columns.date], [0, true, '日期']);
  assert.deepEqual(lines, []);
});

const nth = { date: '#1', description: '#2', amount: '#3', debit: '', credit: '', fitid: '' };

test('沒有標題列、伺服器讀得懂的日期：原封不動送出', () => {
  const text = '戶名：王小明\n20261224,早餐,-65\n20261225,午餐,-120\n';
  const settings = { ...guessSettings(text), columns: nth };
  assert.deepEqual([settings.hasHeader, settings.skipRows], [false, 1]);
  const rows = splitRows(text, ',');
  assert.deepEqual(prepare(text, rows, settings, readStatement(rows, settings)), { content: text, profile: toProfile(settings), lines: [] });
});

test('沒有標題列又是民國年：補上欄名，伺服器說的列數能換回原檔的', () => {
  const text = '1151224,早餐,-65\n1151225,午餐,-120\n';
  const settings = { ...guessSettings(text), columns: nth };
  assert.equal(settings.hasHeader, false);
  const rows = splitRows(text, ',');
  const read = readStatement(rows, settings);
  const { content, profile, lines } = prepare(text, rows, settings, read);
  const again = splitRows(content, ',');
  assert.deepEqual(again[profile.skipRows ?? 0], ['#1', '#2', '#3']);
  assert.equal(originalLine(lines, 2), 1);
  assert.equal(originalLine(lines, 3), 2);
});

test('略過中間看不懂的列以後，每一筆仍然對得回原檔的列數', () => {
  const text = '說明\n日期,金額\n2026/12/01,10\n小計,10\n2026/12/02,20\n合計,30\n';
  const { rows, settings, read: found, ready } = read(text);
  assert.deepEqual(found.map((row) => row.problem), [undefined, 'date', undefined, 'date']);
  const { content, profile, lines } = ready();
  const sent = splitRows(content, ',');
  assert.equal(sent.length, 4);
  // 伺服器的第 3、4 列是資料，原檔分別是第 3、5 列。
  assert.deepEqual([3, 4].map((line) => rows[originalLine(lines, line) - 1][0]), ['2026/12/01', '2026/12/02']);
  assert.deepEqual(readStatement(sent, { ...settings, skipRows: profile.skipRows! }).map((row) => row.amount), [10, 20]);
});

test('存好的格式會重新找標題在第幾列', () => {
  const settings = guessSettings('a\nb\nc\nd\n日期,金額\n2026/12/01,10\n');
  assert.equal(settings.skipRows, 4);
  const saved = toProfile(settings);
  assert.equal(saved.skipRows, 4);
  assert.equal(fitProfile(saved, 'x\n日期,金額\n2026/12/01,10\n').skipRows, 1);
});

test('沒有標題列的格式會重新找第一筆，多出來又看不懂的交易不會不見', () => {
  const saved = toProfile({ ...guessSettings(''), hasHeader: false, skipRows: 2, columns: nth });
  const skip = (text: string) => fitProfile(saved, text).skipRows;
  const row = '2026/12/01,早餐,-65\n';
  assert.equal(skip('戶名\n' + row), 1); // 少一列說明時，第一筆不能被略過
  assert.equal(skip('a\nb\nc\nd\n' + row), 4);
  assert.equal(skip('a\nb\n2026/13/01,壞,-1\n' + row), 2);
  assert.equal(skip('都看不懂\n'), 2);
});

test('自動選用存好的格式：沒有標題列的格式不會套在有標題列的檔案上', () => {
  const bare = { id: 'bare', updatedAt: 2, profile: toProfile({ ...guessSettings(''), hasHeader: false, columns: nth }) };
  const titled = '日期,摘要,金額\n2026/12/01,早餐,-65\n';
  const named = { id: 'named', updatedAt: 1, profile: toProfile(guessSettings(titled)) };
  assert.equal(knownProfile([named, bare, { id: 'broken', updatedAt: 3, profile: null }], titled)?.id, 'named');
  assert.equal(knownProfile([named, bare], '2026/12/01,早餐,-65\n')?.id, 'bare');
  assert.equal(knownProfile([bare], titled), undefined);
});

test('日期與金額', () => {
  assert.equal(readDate('2026/2/30', 'auto'), '');
  assert.equal(readDate('1151224', 'auto'), '2026-12-24');
  assert.equal(readDate('115年12月24日', 'auto'), '2026-12-24');
  assert.equal(readDate('2026/12/24 10:33:20', 'auto'), '2026-12-24');
  assert.equal(readDate('2026.12.24', 'auto'), '2026-12-24');
  assert.equal(readDate('03/04/2026', 'auto'), '2026-03-04');
  assert.equal(readDate('03/04/2026', 'DD/MM/YYYY'), '2026-04-03');
  assert.equal(readDate('115/12/24', 'YYYY/MM/DD'), '');
  assert.deepEqual(['1,234', '(120)', '-$5', '$1,000.50', '0', '', 'abc'].map(readAmount), [1234, -120, -5, 1000.5, null, null, null]);
});

const item = (patch: Partial<DiffItem>): DiffItem => ({ id: 'a', kind: 'statement_only', confidence: 'exact', date: '2026-12-10', direction: 'debit', ledgerAmount: 0, statementAmount: 0, difference: 0, ledgerDescription: '', statementDescription: '', statementLine: 0, ledgerId: '', ...patch });

test('帳上比銀行多還是少，收入和支出的方向相反', () => {
  assert.equal(effect(item({ statementAmount: 320 })), 320); // 銀行扣了、帳上沒扣：帳上比較多
  assert.equal(effect(item({ statementAmount: 320, direction: 'credit' })), -320);
  assert.equal(effect(item({ kind: 'ledger_only', ledgerAmount: 50 })), -50);
  assert.equal(effect(item({ kind: 'amount_mismatch', ledgerAmount: 100, statementAmount: 120 })), 20);
});

test('補記的不再算進差額，標示沒問題的仍然算', () => {
  const items = [item({ id: 'a', statementAmount: 0.1 }), item({ id: 'b', statementAmount: 0.2 }), item({ id: 'c', kind: 'ledger_only', ledgerAmount: 0.3 })];
  assert.equal(summarize(items, {}).gap, 0); // 沒有小數誤差
  assert.deepEqual(summarize(items, { a: 'added', c: 'known' }), { gap: -0.1, known: 1, handled: 2, total: 3 });
});

test('補記取整數以後，差的那幾角仍然算在差額裡；外幣不和台幣相減', () => {
  const items = [item({ id: 'a', statementAmount: 100.5 }), item({ id: 'b', statementAmount: 100.5, direction: 'credit' }), item({ id: 'c', statementAmount: 12.5 })];
  const marks = { a: 'added', b: 'added', c: 'added' } as const;
  assert.equal(summarize(items, marks, { a: { currency: 'TWD', amount: 101 } }).gap, -0.5); // 多扣了 0.5
  assert.equal(summarize(items, marks, { b: { currency: 'TWD', amount: 101 } }).gap, 0.5);
  assert.equal(summarize(items, marks, { c: { currency: 'USD', amount: 12.5 } }).gap, 0);
});

test('台幣帳會記成多少，和伺服器的取整數相同', () => {
  // 伺服器先取兩位小數再四捨五入，見 server/internal/money 的 Round2 與 ToTWD。
  assert.deepEqual([100.5, 100.49, 100.495, 0.5, 0.49, 35].map(wholeTwd), [101, 100, 101, 1, 0, 35]);
  assert.deepEqual([100.5, 1280, 0.07].map(exact), ['100.50', '1,280', '0.07']);
});

test('明細的幣別：寫了外幣就照寫的，寫台幣還要看帳戶，分不出來就請人選', () => {
  const accounts = [{ id: 'bank', name: '銀行', currency: 'TWD' }, { id: 'usd', name: '美元', currency: 'USD' }];
  const of = (currency: string | undefined, accountId: string | null, list = accounts) => statementCurrency({ currency, accountId }, list);
  assert.equal(of('USD', 'usd'), 'USD');
  assert.equal(of('usd ', 'bank'), 'USD');
  assert.equal(of('TWD', 'bank'), 'TWD');
  assert.equal(of(undefined, 'bank'), 'TWD'); // 以前的伺服器沒有寫
  assert.equal(of('TWD', 'usd'), '');
  assert.equal(of('TWD', 'gone'), '');
  assert.equal(of('NT$', 'bank'), '');
  assert.equal(of('TWD', null), '');
  assert.equal(of('TWD', null, accounts.slice(0, 1)), 'TWD');
  assert.equal(statementCurrency({ currency: 'TWD' }, null), '');
});

test('送出去有多大、OFX 有幾筆', () => {
  assert.equal(bodySize({ a: '中"' }), 13);
  assert.equal(megabytes(MAX_BODY), '10');
  assert.equal(megabytes(MAX_BODY + 1), '10.1');
  const row = '<STMTTRN><DTPOSTED>20261201<TRNAMT>-5<FITID>1';
  assert.equal(countOfx(`<OFX>${row}${row}</STMTTRN><stmttrn><DTPOSTED>壞的<TRNAMT>5`), 2);
});

test('明細期間以外的帳上交易不算差異', () => {
  const items = [item({ id: 'in', kind: 'ledger_only', date: '2026-12-31' }), item({ id: 'out', kind: 'ledger_only', date: '2027-01-02' }), item({ id: 'bank', date: '2027-01-02' })];
  const { inside, outside } = splitByPeriod(items, '2026-12-01', '2026-12-31');
  assert.deepEqual([inside.map(({ id }) => id), outside.map(({ id }) => id)], [['in', 'bank'], ['out']]);
});

test('只有一筆剛好等於差額時才指出來', () => {
  const one = item({ id: 'one', statementAmount: 320 });
  const pair = [item({ id: 'x', statementAmount: 40 }), item({ id: 'y', kind: 'ledger_only', ledgerAmount: 40 })];
  assert.equal(culprit([one, ...pair], {}), 'one');
  assert.equal(culprit([one], {}), null); // 只剩一筆，不必提示
  assert.equal(culprit([one, { ...one, id: 'two' }, item({ id: 'z', kind: 'ledger_only', ledgerAmount: 320 })], {}), null);
});

test('去改過的交易，改對或刪掉就算處理好', () => {
  const session = { accountId: 'bank', periodStart: '2026-12-01', periodEnd: '2026-12-31' };
  const wrong = item({ kind: 'amount_mismatch', ledgerAmount: 240, statementAmount: 320 });
  assert.equal(isFixed(wrong, { amount: 320, date: '2026-12-10', accountId: 'bank' }, session), true);
  assert.equal(isFixed(wrong, { amount: 240, date: '2026-12-10', accountId: 'bank' }, session), false);
  assert.equal(isFixed(wrong, null, session), false); // 刪掉以後，銀行那一筆還是沒有記
  const extra = item({ kind: 'ledger_only', ledgerAmount: 50 });
  assert.equal(isFixed(extra, null, session), true);
  assert.equal(isFixed(extra, { amount: 50, date: '2026-12-10', accountId: 'cash' }, session), true);
  assert.equal(isFixed(extra, { amount: 50, date: '2026-12-10', accountId: 'bank' }, session), false);
});

test('摘要裡的引號不會吃掉後面幾列，沒有關好的引號說得出第幾列', () => {
  const fine = read('日期,金額,摘要\n2026/12/01,-5,24" 螢幕\n2026/12/02,-6,早餐\n');
  assert.deepEqual(short(fine.read), [['2026-12-01', -5, '24" 螢幕'], ['2026-12-02', -6, '早餐']]);
  const open = read('日期,金額,摘要\n2026/12/01,-5,好\n2026/12/02,-6,"24 吋\n2026/12/03,-7,早餐\n');
  assert.deepEqual(open.read.map((row) => [row.line, row.problem]), [[2, undefined], [3, 'quote']]);
});

test('格子錯開的列要說，同名的欄可以選', () => {
  const shifted = read('日期,金額,摘要\n2026/12/01,-5,全聯,內湖\n2026/12/02,-6,早餐\n2026/12/03,-7,午餐\n');
  assert.deepEqual(shifted.read.map((row) => row.problem), ['extra', undefined, undefined]);
  const text = '日期,金額,金額\n2026/12/01,-5,-50\n';
  const rows = splitRows(text, ',');
  const settings = guessSettings(text);
  assert.deepEqual(headersOf(rows, settings), ['日期', '金額', '金額 (2)']);
  const second = { ...settings, columns: { ...settings.columns, amount: '金額 (2)' } };
  const found = readStatement(rows, second);
  assert.equal(found[0].amount, -50);
  assert.equal(prepare(text, rows, second, found).content.split('\n')[0], '"日期","金額","金額 (2)"');
});
