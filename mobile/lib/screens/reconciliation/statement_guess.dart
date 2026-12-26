import 'dart:math';

import '../../files/delimited_text.dart';
import 'statement.dart';

/// 分隔符號可能是這三種。
const statementDelimiters = [',', ';', '\t'];

/// 標題前面最多找幾列。
const maxSkipRows = 50;

/// 常見的格式，欄名可以再調整。文字的鍵寫在畫面那邊。
const statementTemplates = [
  StatementFormat(
    columns: {
      StatementColumn.date: '日期',
      StatementColumn.amount: '金額',
      StatementColumn.description: '摘要',
    },
  ),
  StatementFormat(
    columns: {
      StatementColumn.date: '日期',
      StatementColumn.debit: '借方金額',
      StatementColumn.credit: '貸方金額',
      StatementColumn.description: '摘要',
    },
  ),
  StatementFormat(
    card: true,
    columns: {
      StatementColumn.date: '消費日',
      StatementColumn.amount: '新台幣金額',
      StatementColumn.description: '消費明細',
    },
  ),
];

RegExp _like(String pattern) => RegExp(pattern, caseSensitive: false);

/// 越前面的寫法越確定，所以先找。
final _dateNames = [
  _like(r'^(交易|消費|記帳)日期?$'),
  _like(r'^日期$'),
  _like('日期|消費日|交易日|帳務日'),
  _like('date'),
];
final _debitNames = [
  _like('^(支出|提出|借方|提款|支取)'),
  _like('支出|提出|借方|提款|支取|withdraw|debit'),
];
final _creditNames = [
  _like('^(存入|貸方|收入|存款)'),
  _like('存入|貸方|收入|存款|deposit|credit'),
];
final _amountNames = [
  _like(r'^(新?[台臺]幣)?金額$'),
  _like('[台臺]幣.*金額'),
  _like('金額|amount'),
];
final _textNames = [
  _like(r'^(摘要|說明|消費明細|交易說明|交易摘要)$'),
  _like('摘要|說明|明細|商店|特店|description|memo|payee'),
  _like('備註|note'),
];
final _idNames = [_like(r'^(fitid|交易識別碼)$')];

/// 餘額和外幣的那一欄不是要比的金額。
final _notAmount = _like('餘額|外幣|原幣|balance');
final _charge = RegExp('消費');

String _find(Iterable<String> headers, List<RegExp> patterns) {
  for (final pattern in patterns) {
    for (final header in headers) {
      if (header.isNotEmpty && pattern.hasMatch(header)) return header;
    }
  }
  return '';
}

Map<StatementColumn, String> _guessColumns(List<String> headers) {
  final debit = _find(headers, _debitNames);
  final credit = _find(headers, _creditNames);
  final split = debit.isNotEmpty && credit.isNotEmpty && debit != credit;
  return {
    StatementColumn.date: _find(headers, _dateNames),
    StatementColumn.amount: split
        ? ''
        : _find(
            headers.where((header) => !_notAmount.hasMatch(header)),
            _amountNames,
          ),
    StatementColumn.debit: split ? debit : '',
    StatementColumn.credit: split ? credit : '',
    StatementColumn.description: _find(headers, _textNames),
    StatementColumn.fitid: _find(headers, _idNames),
  }..removeWhere((_, name) => name.isEmpty);
}

bool _isDate(String cell) => readDate(cell, 'auto').isNotEmpty;

/// 看內容猜格式：分隔符號、標題在第幾列、哪一欄是什麼。猜不到的欄位留空，請人
/// 自己選。[card] 是這個帳戶是信用卡。
StatementFormat guessFormat(String text, {bool card = false}) {
  final head = text.substring(0, min(text.length, 40000));
  var delimiter = ',', rows = <DelimitedRow>[], widest = -1;
  for (final one in statementDelimiters) {
    final seen = splitRows(head, one, most: 60);
    final width = seen.fold(0, (sum, row) => sum + row.cells.length - 1);
    if (width > widest) (delimiter, rows, widest) = (one, seen, width);
  }

  // 銀行常在標題前面放戶名、帳號、查詢期間。
  final header = rows.take(30).toList().indexWhere((row) {
    final columns = _guessColumns(row.cells);
    return columns.containsKey(StatementColumn.date) &&
        StatementFormat(columns: columns).hasAmount &&
        !row.cells.any(_isDate);
  });
  if (header >= 0) {
    final columns = _guessColumns(rows[header].cells);
    final format = StatementFormat(
      delimiter: delimiter,
      skipRows: header,
      columns: columns,
    );
    if (!columns.containsKey(StatementColumn.amount)) return format;
    final good = readStatement(
      rows,
      format,
    ).where((row) => row.problem == null);
    final charges =
        good.isNotEmpty &&
        good.where((row) => row.amount > 0).length * 2 >= good.length;
    final names = [
      columns[StatementColumn.date],
      columns[StatementColumn.description],
      columns[StatementColumn.amount],
    ].nonNulls.join();
    return format.copyWith(card: charges && (card || _charge.hasMatch(names)));
  }

  // 沒有標題列：第一個有日期的那一列就是資料。
  final first = rows.indexWhere((row) => row.cells.any(_isDate));
  if (first < 0) return StatementFormat(delimiter: delimiter);
  final cells = rows[first].cells;
  // 前一列欄數相同、沒有日期，那是沒見過的標題寫法。
  final above = first > 0 ? rows[first - 1].cells : const <String>[];
  final titled =
      above.length == cells.length &&
      above.where((cell) => cell.isNotEmpty).length > 1;
  final format = StatementFormat(
    delimiter: delimiter,
    skipRows: titled ? first - 1 : first,
    hasHeader: titled,
  );
  final headers = headersOf(rows, format);
  final date = cells.indexWhere(_isDate);
  final words = cells.indexWhere(
    (cell) => cell.isNotEmpty && readAmount(cell) == null && !_isDate(cell),
  );
  return format.copyWith(
    columns: {
      StatementColumn.date: ?headers.elementAtOrNull(date),
      if (words >= 0)
        StatementColumn.description: ?headers.elementAtOrNull(words),
    },
  );
}

/// 套用存好的格式。前面的說明有幾列每次不一定一樣，所以重新找一次標題或第一筆
/// 在哪裡。
StatementFormat fitFormat(StatementFormat saved, String text) {
  final rows = splitRows(text, saved.delimiter, most: maxSkipRows + 1);
  if (saved.hasHeader) {
    final at = rows.indexWhere(
      (row) => saved.columns.values.every(row.cells.contains),
    );
    return at < 0 ? saved : saved.copyWith(skipRows: at);
  }
  final first = readStatement(
    rows,
    saved.copyWith(skipRows: 0),
  ).indexWhere((row) => row.problem == null);
  if (first < 0) return saved;
  // 多出來的列和資料一樣寬時，可能是看不懂的交易，留著讓人看到，不能當成
  // 說明列略過。
  var at = first;
  while (at > saved.skipRows &&
      rows[at - 1].cells.length == rows[first].cells.length) {
    at--;
  }
  return saved.copyWith(skipRows: at);
}

/// 存在伺服器上的一種格式。[format] 讀不懂時是 null。
typedef SavedFormat = ({
  String id,
  String name,
  StatementFormat? format,
  num updatedAt,
});

/// 存好的格式裡最近用過、而且這個檔案每一欄都對得上的那一個。那是人確認過的，
/// 比猜的優先。
SavedFormat? knownFormat(List<SavedFormat> saved, String text) {
  final titled = guessFormat(text).hasHeader;
  final split = <String, List<DelimitedRow>>{};
  final latest = [...saved]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  for (final one in latest) {
    final format = one.format;
    // 沒有欄名的格式只看第幾欄，什麼檔案都對得上，所以只用在也沒有標題列的檔案。
    if (format == null || !format.hasHeader && titled) continue;
    final fitted = fitFormat(format, text);
    final rows = split[fitted.delimiter] ??= splitRows(text, fitted.delimiter);
    final headers = headersOf(rows, fitted);
    if (checkFormat(fitted, headers) != null) continue;
    if (readStatement(
      rows,
      fitted,
      headers: headers,
    ).any((row) => row.problem == null)) {
      return one;
    }
  }
  return null;
}
