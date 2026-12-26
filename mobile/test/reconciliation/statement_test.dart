// 帳單解析，例子和網頁的 tests/lib/reconcileStatement.test.ts 相同，後面多測編碼。
import 'dart:convert';
import 'dart:typed_data';

import 'package:assetpilot/screens/reconciliation/delimited_text.dart';
import 'package:assetpilot/screens/reconciliation/statement.dart';
import 'package:assetpilot/screens/reconciliation/statement_guess.dart';
import 'package:assetpilot/screens/reconciliation/text_file.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Read = ({
  StatementFormat format,
  List<DelimitedRow> rows,
  List<StatementRow> read,
  FormatProblem? problem,
  PreparedStatement Function() ready,
});

_Read _read(String text, {bool card = false}) {
  final format = guessFormat(text, card: card);
  final rows = splitRows(text, format.delimiter);
  final read = readStatement(rows, format);
  return (
    format: format,
    rows: rows,
    read: read,
    problem: checkFormat(format, headersOf(rows, format))?.problem,
    ready: () => prepareStatement(text, rows, format, read),
  );
}

List<Object> _short(List<StatementRow> rows) => [
  for (final row in rows) [row.date, row.amount, row.description],
];

const _date = StatementColumn.date;
const _amount = StatementColumn.amount;
const _debit = StatementColumn.debit;
const _credit = StatementColumn.credit;
const _text = StatementColumn.description;

const _nth = {_date: '#1', _text: '#2', _amount: '#3'};

void main() {
  test('常見的銀行明細：前面有說明列、支出和存入分開', () {
    const text =
        '戶名：王小明\n帳號,123-456\n交易日期,摘要,支出金額,存入金額,帳戶餘額\n'
        '2026/12/01,薪資,,"52,000","60,000"\n'
        '2026/12/03,ATM 提款,"3,000",,"57,000"\n';
    final r = _read(text);
    expect(r.problem, isNull);
    expect(r.format.skipRows, 2);
    expect(r.format.columns, {
      _date: '交易日期',
      _debit: '支出金額',
      _credit: '存入金額',
      _text: '摘要',
    });
    expect(_short(r.read), [
      ['2026-12-01', 52000, '薪資'],
      ['2026-12-03', -3000, 'ATM 提款'],
    ]);
    expect(r.read.first.line, 4);
    expect(r.ready().content, text, reason: '伺服器本來就讀得懂，原封不動');
  });

  test('分號、Tab 都認得，信用卡的正數是消費', () {
    for (final delimiter in [';', '\t']) {
      final r = _read(
        [
          ['消費日', '消費明細', '新臺幣金額'],
          ['2026/12/05', '全聯', '185'],
          ['2026/12/06', '退款', '-60'],
        ].map((cells) => cells.join(delimiter)).join('\n'),
      );
      expect(r.format.delimiter, delimiter);
      expect(r.format.card, isTrue);
      expect(_short(r.read), [
        ['2026-12-05', -185, '全聯'],
        ['2026-12-06', 60, '退款'],
      ]);
    }
    const plain = '日期,金額\n2026/12/05,185\n';
    expect(_read(plain, card: true).format.card, isTrue);
    expect(_read(plain).format.card, isFalse);
  });

  test('民國年會換成西元再送出，列數不變', () {
    final r = _read('日期,摘要,金額\n115/12/24,早餐,-65\n');
    expect(_short(r.read), [
      ['2026-12-24', -65, '早餐'],
    ]);
    final (:content, :format, :lines) = r.ready();
    expect(content, '"日期","摘要","金額"\n"2026-12-24","早餐","-65"');
    expect(format.skipRows, 0);
    expect(format.hasHeader, isTrue);
    expect(format.columns[_date], '日期');
    expect(lines, isEmpty);
  });

  test('沒有標題列、伺服器讀得懂的日期：原封不動送出', () {
    const text = '戶名：王小明\n20261224,早餐,-65\n20261225,午餐,-120\n';
    final format = guessFormat(text).copyWith(columns: _nth);
    expect([format.hasHeader, format.skipRows], [false, 1]);
    final rows = splitRows(text, ',');
    final ready = prepareStatement(
      text,
      rows,
      format,
      readStatement(rows, format),
    );
    expect(ready.content, text);
    expect(ready.format.toJson(), format.toJson());
    expect(ready.lines, isEmpty);
  });

  test('沒有標題列又是民國年：補上欄名，伺服器說的列數能換回原檔的', () {
    const text = '1151224,早餐,-65\n1151225,午餐,-120\n';
    final format = guessFormat(text).copyWith(columns: _nth);
    expect(format.hasHeader, isFalse);
    final rows = splitRows(text, ',');
    final ready = prepareStatement(
      text,
      rows,
      format,
      readStatement(rows, format),
    );
    final again = splitRows(ready.content, ',');
    expect(again[ready.format.skipRows].cells, ['#1', '#2', '#3']);
    expect(originalLine(ready.lines, 2), 1);
    expect(originalLine(ready.lines, 3), 2);
  });

  test('略過中間看不懂的列以後，每一筆仍然對得回原檔的列數', () {
    final r = _read('說明\n日期,金額\n2026/12/01,10\n小計,10\n2026/12/02,20\n合計,30\n');
    expect(
      [for (final row in r.read) row.problem],
      [null, RowProblem.date, null, RowProblem.date],
    );
    final ready = r.ready();
    final sent = splitRows(ready.content, ',');
    expect(sent, hasLength(4));
    // 伺服器的第 3、4 列是資料，原檔分別是第 3、5 列。
    expect(
      [
        for (final line in [3, 4])
          r.rows[originalLine(ready.lines, line) - 1].cells.first,
      ],
      ['2026/12/01', '2026/12/02'],
    );
    final again = readStatement(
      sent,
      r.format.copyWith(skipRows: ready.format.skipRows),
    );
    expect([for (final row in again) row.amount], [10, 20]);
  });

  test('存好的格式會重新找標題在第幾列', () {
    final format = guessFormat('a\nb\nc\nd\n日期,金額\n2026/12/01,10\n');
    expect(format.skipRows, 4);
    final saved = StatementFormat.fromJson(format.toJson());
    expect(saved.skipRows, 4);
    expect(fitFormat(saved, 'x\n日期,金額\n2026/12/01,10\n').skipRows, 1);
  });

  test('沒有標題列的格式會重新找第一筆，多出來又看不懂的交易不會不見', () {
    const saved = StatementFormat(hasHeader: false, skipRows: 2, columns: _nth);
    int skip(String text) => fitFormat(saved, text).skipRows;
    const row = '2026/12/01,早餐,-65\n';
    expect(skip('戶名\n$row'), 1, reason: '少一列說明時，第一筆不能被略過');
    expect(skip('a\nb\nc\nd\n$row'), 4);
    expect(skip('a\nb\n2026/13/01,壞,-1\n$row'), 2);
    expect(skip('都看不懂\n'), 2);
  });

  test('自動選用存好的格式：沒有標題列的格式不會套在有標題列的檔案上', () {
    const titled = '日期,摘要,金額\n2026/12/01,早餐,-65\n';
    SavedFormat saved(String id, num at, StatementFormat? format) =>
        (id: id, name: id, format: format, updatedAt: at);
    final bare = saved(
      'bare',
      2,
      const StatementFormat(hasHeader: false, columns: _nth),
    );
    final named = saved('named', 1, guessFormat(titled));
    final broken = saved('broken', 3, null);
    expect(knownFormat([named, bare, broken], titled)?.id, 'named');
    expect(knownFormat([named, bare], '2026/12/01,早餐,-65\n')?.id, 'bare');
    expect(knownFormat([bare], titled), isNull);
  });

  test('日期與金額', () {
    expect(readDate('2026/2/30', 'auto'), '');
    expect(readDate('1151224', 'auto'), '2026-12-24');
    expect(readDate('115年12月24日', 'auto'), '2026-12-24');
    expect(readDate('2026/12/24 10:33:20', 'auto'), '2026-12-24');
    expect(readDate('2026.12.24', 'auto'), '2026-12-24');
    expect(readDate('03/04/2026', 'auto'), '2026-03-04');
    expect(readDate('03/04/2026', 'DD/MM/YYYY'), '2026-04-03');
    expect(readDate('115/12/24', 'YYYY/MM/DD'), '');
    expect(
      ['1,234', '(120)', '-\$5', '\$1,000.50', '0', '', 'abc'].map(readAmount),
      [1234, -120, -5, 1000.5, null, null, null],
    );
    expect(['5.', '.5', '+7', "'-8"].map(readAmount), [5, .5, 7, -8]);
  });

  test('摘要裡的引號不會吃掉後面幾列，沒有關好的引號說得出第幾列', () {
    final fine = _read('日期,金額,摘要\n2026/12/01,-5,24" 螢幕\n2026/12/02,-6,早餐\n');
    expect(_short(fine.read), [
      ['2026-12-01', -5, '24" 螢幕'],
      ['2026-12-02', -6, '早餐'],
    ]);
    final open = _read(
      '日期,金額,摘要\n2026/12/01,-5,好\n2026/12/02,-6,"24 吋\n2026/12/03,-7,早餐\n',
    );
    expect(
      [for (final row in open.read) (row.line, row.problem)],
      [(2, null), (3, RowProblem.quote)],
    );
    // 引號裡的逗號、換行和兩個引號都是內容。
    final inside = splitRows('a,"b,1\n""c""",d\n', ',');
    expect(inside.single.cells, ['a', 'b,1\n"c"', 'd']);
    expect(inside.single.broken, isFalse);
  });

  test('格子錯開的列要說，同名的欄可以選', () {
    final shifted = _read(
      '日期,金額,摘要\n2026/12/01,-5,全聯,內湖\n2026/12/02,-6,早餐\n2026/12/03,-7,午餐\n',
    );
    expect(
      [for (final row in shifted.read) row.problem],
      [RowProblem.extra, null, null],
    );
    const text = '日期,金額,金額\n2026/12/01,-5,-50\n';
    final rows = splitRows(text, ',');
    final format = guessFormat(text);
    expect(headersOf(rows, format), ['日期', '金額', '金額 (2)']);
    final second = format.copyWith(
      columns: {...format.columns, _amount: '金額 (2)'},
    );
    final found = readStatement(rows, second);
    expect(found.first.amount, -50);
    expect(
      prepareStatement(text, rows, second, found).content.split('\n').first,
      '"日期","金額","金額 (2)"',
    );
  });

  test('外幣明細用台幣那一欄，餘額和原幣不會被當成金額', () {
    final r = _read(
      '消費日期,商店,外幣金額,幣別,新臺幣金額,餘額\n'
      '2026/12/05,AMAZON,12.50,USD,405,900\n'
      '2026/12/06,APPLE,3.99,USD,129,771\n'
      '合計,,,,534,\n',
    );
    expect(r.format.columns[_amount], '新臺幣金額');
    expect(_short(r.read.take(2).toList()), [
      ['2026-12-05', -405, 'AMAZON'],
      ['2026-12-06', -129, 'APPLE'],
    ]);
    expect(r.read.last.problem, RowProblem.date);
  });

  test('Big5 的檔案讀得出中文，後半是反斜線或直線的字也對', () {
    // 用 Python 的 cp950 編出來的，不是從 App 的表反推。
    final file = base64Decode(
      'pOm0wSy6S61uLKr3w0INCjIwMjYvMTIvMDEspf7BcLrWp1GkpKTfILNcpVy7XCwtNjUN'
      'CjExNS8xMi8wMiz52Pna+db51/nb+dwsKDEyMCkNCg==',
    );
    final text = decodeText(file);
    expect(
      text,
      '日期,摘要,金額\r\n2026/12/01,全聯福利中心 許功蓋,-65\r\n'
      '115/12/02,裏恒碁銹粧嫺,(120)\r\n',
    );
    expect(unreadable(text), 0);
    expect(_short(_read(text).read), [
      ['2026-12-01', -65, '全聯福利中心 許功蓋'],
      ['2026-12-02', -120, '裏恒碁銹粧嫺'],
    ]);
  });

  test('Big5 每一組位元組都和 WHATWG 標準的對照表相同', () {
    // 數字由標準的 index-big5.txt 算出來。
    var hash = 0, readable = 0;
    for (var lead = 0x81; lead <= 0xfe; lead++) {
      for (var trail = 0; trail < 256; trail++) {
        final text = decodeBig5(Uint8List.fromList([lead, trail]));
        if (unreadable(text) == 0) readable++;
        for (final unit in text.codeUnits) {
          hash = (hash * 31 + unit) % 1000000007;
        }
      }
    }
    expect((hash, readable), (445389760, 18594));
  });

  test('兩種編碼都讀不懂的字會留下記號，不會吃掉後面的列', () {
    final text = decodeText(
      Uint8List.fromList([0xff, 0x2c, 0x31, 0x0a, 0xa4, 0x0a, 0x32]),
    );
    expect(unreadable(text), 2);
    expect(text.split('\n'), hasLength(3));
  });

  test('UTF-8 有沒有記號、UTF-16 都讀得懂', () {
    const text = '日期,金額\n2026/12/01,-5\n';
    Uint8List bytes(List<int> list) => Uint8List.fromList(list);
    expect(decodeText(bytes(utf8.encode(text))), text);
    expect(
      splitRows(
        decodeText(bytes([0xef, 0xbb, 0xbf, ...utf8.encode(text)])),
        ',',
      ).first.cells,
      ['日期', '金額'],
    );
    final units = text.codeUnits;
    expect(
      decodeText(
        bytes([
          0xff,
          0xfe,
          for (final unit in units) ...[unit & 0xff, unit >> 8],
        ]),
      ),
      text,
    );
    expect(
      decodeText(
        bytes([
          0xfe,
          0xff,
          for (final unit in units) ...[unit >> 8, unit & 0xff],
        ]),
      ),
      text,
    );
  });
}
