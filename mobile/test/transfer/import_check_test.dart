// 和網頁的 tests/lib/importCsv.test.ts 同一組例子。
import 'package:assetpilot/screens/transfer/csv_rows.dart';
import 'package:assetpilot/screens/transfer/import_check.dart';
import 'package:assetpilot/screens/transfer/import_mapping.dart';
import 'package:assetpilot/screens/transfer/import_modules.dart';
import 'package:flutter_test/flutter_test.dart';

const none = BookedData(transactions: []);

({
  ModuleRule module,
  FieldMap mapping,
  List<CsvRow> rows,
  List<CsvRow> sent,
  Checked checked,
})
plan(
  String text, {
  BookedData known = none,
  Map<String, String> change = const {},
}) {
  final file = readCsv(text);
  final module = moduleOf(guessModule(file.names));
  final mapping = {...guessMapping(module, file.names), ...change};
  final sent = mapRows(module, file.rows, mapping);
  return (
    module: module,
    mapping: mapping,
    rows: file.rows,
    sent: sent,
    checked: checkRows(module, sent, known),
  );
}

List<(int, RowProblem)> problems(Checked checked) => [
  for (final (:row, :problem) in checked.problems) (row, problem),
];

void main() {
  test('自己匯出的欄名會認出是哪一種資料，內容一字不改', () {
    for (final module in transferModules) {
      final headers = [for (final field in module.fields) field.title];
      expect(guessModule(headers), module.kind);
      final mapping = guessMapping(module, headers);
      expect(missingFields(module, mapping), isEmpty);
      final row = {for (final header in headers) header: 'x', '交易 ID': '7'};
      expect(mapRows(module, [row], mapping), [row]);
    }
  });

  test('別的 App 的欄名會猜，猜不到類型時可以整份當成支出', () {
    final p = plan(
      'Date,Amount,Memo\n2026/1/2,120,午餐\n',
      change: {'type': '=支出'},
    );
    expect(
      [p.mapping['date'], p.mapping['amount'], p.mapping['note']],
      ['Date', 'Amount', 'Memo'],
    );
    expect(
      missingFields(p.module, {
        ...p.mapping,
        'type': '',
      }).map((field) => field.key),
      ['type'],
    );
    final row = p.sent.single;
    expect(
      [row['日期'], row['金額'], row['備註'], row['類型']],
      ['2026/1/2', '120', '午餐', '支出'],
    );
  });

  test('兩欄對調時不會互相蓋掉', () {
    final row = plan(
      '日期,類型,金額,備註,帳戶\n2026-01-02,支出,1,錢包,午餐\n',
      change: {'note': '帳戶', 'account': '備註'},
    ).sent.single;
    expect([row['備註'], row['帳戶']], ['午餐', '錢包']);
  });

  test('會新增、會略過、有問題的分開算，重複的看筆數', () {
    const row = '2026/1/2,支出,5,飲食 > 午餐,錢包,便當\n';
    final checked = plan(
      '日期,類型,金額,分類,帳戶,備註\n$row${row}2026-01-03,支出,7,新分類,新帳戶,\n'
      '2026-02-30,支出,7,,,\n2026-01-03,支出,"1,23",,,\n2026-01-03,別的,7,,,\n',
      known: const BookedData(
        accounts: [
          {'id': 'a', 'name': '錢包'},
        ],
        categories: [
          {'id': 'c', 'name': '午餐', 'type': 'expense'},
        ],
        transactions: [
          {
            'date': '2026-01-02',
            'type': 'expense',
            'amount': '5.00',
            'accountId': 'a',
            'categoryId': 'c',
            'note': '便當',
            'currency': 'TWD',
          },
        ],
      ),
    ).checked;
    expect([checked.fresh, checked.skipped], [2, 1]);
    expect(problems(checked), [
      (5, RowProblem.date),
      (6, RowProblem.amount),
      (7, RowProblem.type),
    ]);
    expect(
      [checked.accounts, checked.categories],
      [
        ['新帳戶'],
        ['新分類'],
      ],
    );
  });

  test('帳戶與分類：同名略過，找不到上層要說', () {
    final accounts = plan(
      '帳戶名稱,結帳日\n錢包,\n新的,5\n新的,5\n卡,32\n',
      known: const BookedData(
        accounts: [
          {'id': 'a', 'name': '錢包'},
        ],
      ),
    ).checked;
    expect([accounts.fresh, accounts.skipped], [1, 2]);
    expect(problems(accounts), [(5, RowProblem.day)]);
    final categories = plan('類型,分類名稱,上層分類\n支出,早餐,飲食\n支出,飲食,\n支出,油錢,車\n')
        .checked;
    expect(categories.fresh, 2);
    expect(problems(categories), [(4, RowProblem.parent)]);
  });

  test('股票的千分位逗號會拿掉，位置不對的不猜', () {
    final p = plan(
      '日期,股票代號,類型,股數,成交價\n2026-01-02,2330,買進,"1,000",980\n'
      '2026-01-02,2330,買進,"1,00",980\n',
    );
    expect(p.module.kind, TransferKind.stockTransactions);
    expect([for (final row in p.sent) row['股數']], ['1000', '1,00']);
    expect(problems(p.checked), [(3, RowProblem.number)]);
  });

  test('股利兩欄都空的不匯入，股票交易沒有類型的也不匯入', () {
    expect(
      problems(
        plan('日期,股票代號,現金股利,股票股利\n2026-01-02,2330,,\n2026-01-02,2330,5,\n')
            .checked,
      ),
      [(2, RowProblem.empty)],
    );
    expect(
      problems(plan('日期,股票代號,類型,股數,成交價\n2026-01-02,2330,,1000,0\n').checked),
      [(2, RowProblem.type)],
    );
  });

  test('沒成功的列保留原本的內容，加上原因，再下載一次也不會多一欄', () {
    final file = readCsv('日期,備註,錯誤原因\n壞,"a,b",舊的\n好,,\n');
    expect(
      failedCsv(file, [(row: 2, reason: '日期不對')], '錯誤原因'),
      '\uFEFF日期,備註,錯誤原因\r\n壞,"a,b",日期不對\r\n',
    );
  });

  test('數字與日期', () {
    expect(['', '1,234.5', '-3'].map(readNumber), [null, 1234.5, -3]);
    expect(readNumber('12,34'), isNaN);
    expect(['1e3', '.5', '5.', '0x10', '+7'].map(readNumber), [
      1000,
      .5,
      5,
      16,
      7,
    ]);
    expect(['5元', '1 2', '-0x1', '--1'].map(readNumber), everyElement(isNaN));
    expect(['20260102', '2026/1/2', '2026-02-30', '1/2/2026'].map(validDate), [
      '2026-01-02',
      '2026-01-02',
      '',
      '',
    ]);
  });

  test('民國年換成西元，看不懂的原樣送出', () {
    String date(String text) =>
        plan('日期,類型,金額\n$text,支出,1\n').sent.single['日期']!;
    expect(
      [
        '115/12/24',
        '1151224',
        '民國115年12月24日',
        '115.12.24',
        '115-1-2 08:30',
        '115/2/30',
        '1/2/2026',
      ].map(date),
      [
        '2026-12-24',
        '2026-12-24',
        '2026-12-24',
        '2026-12-24',
        '2026-01-02',
        '115/2/30',
        '1/2/2026',
      ],
    );
  });

  test('五千筆算得完，不會越來越慢', () {
    final text = [
      '日期,類型,金額,備註',
      for (var i = 0; i < 5000; i++) '2026-01-02,支出,${i + 1},第 $i 筆',
    ].join('\n');
    final watch = Stopwatch()..start();
    expect(plan(text).checked.fresh, 5000);
    expect(watch.elapsedMilliseconds, lessThan(5000));
  });

  test('格子錯開的列不送出，列號仍然是檔案裡的，三個數字加起來等於全部', () {
    final file = readCsv(
      '日期,類型,金額,備註\n\n2026-01-02,支出,5,全聯,內湖\n'
      '2026-01-03,支出,60,"上\n下"\n壞,支出,70,午餐\n2026-01-05,支出,80\n',
    );
    // 空白列也算一列，一格裡換行不算。
    expect(
      [file.extra, file.short, file.broken],
      [
        [3],
        [6],
        0,
      ],
    );
    final (:rows, :fileRows) = sendable(file);
    expect(fileRows, [4, 5, 6]);
    final checked = withFileRows(
      checkRows(moduleOf(TransferKind.transactions), rows, none),
      fileRows,
      file.extra,
    );
    expect(checked.fresh, 2);
    expect(problems(checked), [(3, RowProblem.extra), (5, RowProblem.date)]);
    // 下載回去的那一列每一格都在，原因放在最後。
    expect(
      failedCsv(file, [
        (row: 3, reason: '錯開'),
        (row: 5, reason: '日期不對'),
      ], '錯誤原因'),
      '\uFEFF日期,類型,金額,備註,,錯誤原因\r\n2026-01-02,支出,5,全聯,內湖,錯開\r\n'
      '壞,支出,70,午餐,,日期不對\r\n',
    );
    // 沒有改就再匯入一次，仍然認得出是錯開的。
    expect(readCsv('日期,備註,,錯誤原因\n1,全聯,內湖,錯開\n2,午餐,,日期不對\n').extra, [2]);
  });
}
