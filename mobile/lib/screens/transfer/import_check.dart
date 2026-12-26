import 'dart:convert';

import 'csv_rows.dart';
import 'import_mapping.dart';
import 'import_modules.dart';

/// 帳上已經有的內容，用來估計哪些會略過。
class BookedData {
  const BookedData({
    this.accounts = const [],
    this.categories = const [],
    this.transactions,
  });

  final List<Map> accounts, categories;

  /// null 是還不知道。
  final List<Map>? transactions;
}

/// 一列為什麼不會匯入。
enum RowProblem {
  date,
  amount,
  type,
  name,
  symbol,
  number,
  day,
  parent,
  empty,
  extra,
}

typedef RowIssue = ({int row, RowProblem problem});

class Checked {
  const Checked({
    required this.fresh,
    required this.skipped,
    this.problems = const [],
    this.accounts = const [],
    this.categories = const [],
  });

  final int fresh, skipped;

  /// row 是檔案的第幾列，標題是第 1 列。
  final List<RowIssue> problems;

  /// 會自動建立的帳戶與分類。
  final List<String> accounts, categories;
}

final _decimal = RegExp(
  r'^[+-]?(\d+\.?\d*|\.\d+)(e[+-]?\d+)?$',
  caseSensitive: false,
);
final _radix = RegExp(r'^0([xob])([\da-f]+)$', caseSensitive: false);

/// 和伺服器一樣照 JavaScript 的 `Number()` 讀，看不懂是 NaN。
double _number(String text) {
  final value = text.trim();
  if (value.isEmpty) return 0;
  if (_decimal.hasMatch(value)) return double.parse(value);
  final other = _radix.firstMatch(value);
  if (other == null) return double.nan;
  final radix = switch (other[1]!.toLowerCase()) {
    'x' => 16,
    'o' => 8,
    _ => 2,
  };
  return int.tryParse(other[2]!, radix: radix)?.toDouble() ?? double.nan;
}

/// 千分位要每三位一個逗號，不對時不猜，是 NaN。空白是 null。
double? readNumber(String text) {
  final value = text.trim();
  if (value.isEmpty) return null;
  if (!value.contains(',')) return _number(value);
  return grouped.hasMatch(value)
      ? _number(value.replaceAll(',', ''))
      : double.nan;
}

final _compactDate = RegExp(r'^(\d{4})(\d{2})(\d{2})$');
final _date = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})$');

/// 伺服器看得懂的日期，寫成 `2026-01-02`。看不懂或沒有這一天時是空字串。
String validDate(String text) {
  final value = text.trim();
  final parts = _compactDate.firstMatch(value) ?? _date.firstMatch(value);
  if (parts == null) return '';
  return isoDate(
        int.parse(parts[1]!),
        int.parse(parts[2]!),
        int.parse(parts[3]!),
      ) ??
      '';
}

const _types = {
  '收入': 'income',
  '支出': 'expense',
  '轉出': 'transfer_out',
  '轉入': 'transfer_in',
};

String _categoryType(String text) => switch (text) {
  '收入' || 'income' => 'income',
  '支出' || 'expense' => 'expense',
  _ => '',
};

String _text(Object? value) => value == null ? '' : '$value';

String _transactionKey({
  required String date,
  required String type,
  required double amount,
  required String currency,
  required String account,
  required String category,
  required String note,
}) => jsonEncode([
  date,
  type,
  (amount * 100).round(),
  currency.isEmpty ? 'TWD' : currency,
  account,
  type.startsWith('transfer') ? '' : category,
  note,
]);

/// 匯入以前先看一遍。規則和伺服器相同，但重複的只能估計，真正的筆數以匯入結果為準。
Checked checkRows(ModuleRule module, List<CsvRow> sent, BookedData known) {
  final check = switch (module.kind) {
    TransferKind.transactions => _Transactions(known),
    TransferKind.accounts => _Accounts(known),
    TransferKind.categories => _Categories(module, sent, known),
    _ => _Stocks(module.kind),
  };
  var fresh = 0, skipped = 0;
  final problems = <RowIssue>[];
  for (final (index, row) in sent.indexed) {
    switch (check.row((key) => readField(module, row, key))) {
      case null:
        fresh++;
      case _Same():
        skipped++;
      case _Bad(:final problem):
        problems.add((row: index + 2, problem: problem));
    }
  }
  return Checked(
    fresh: fresh,
    skipped: skipped,
    problems: problems,
    accounts: [...check.newAccounts],
    categories: [...check.newCategories],
  );
}

typedef _Read = String Function(String key);

/// 這一列不會新增的原因。
sealed class _Not {
  const _Not();
}

class _Same extends _Not {
  const _Same();
}

class _Bad extends _Not {
  const _Bad(this.problem);

  final RowProblem problem;
}

abstract class _Check {
  final newAccounts = <String>{}, newCategories = <String>{};

  /// 會新增時是 null。
  _Not? row(_Read at);
}

class _Transactions extends _Check {
  _Transactions(BookedData known) {
    String name(Map row) => _text(row['name']).trim();
    final accounts = {
      for (final row in known.accounts) _text(row['id']): name(row),
    };
    final categories = {
      for (final row in known.categories) _text(row['id']): name(row),
    };
    _accounts.addAll(accounts.values);
    for (final row in known.categories) {
      _categories.add((_text(row['type']), name(row)));
    }
    for (final tx in known.transactions ?? const <Map>[]) {
      final amount = _number(_text(tx['amount']));
      if (!amount.isFinite) continue;
      final key = _transactionKey(
        date: _text(tx['date']),
        type: _text(tx['type']),
        amount: amount,
        currency: _text(tx['currency']),
        account: accounts[_text(tx['accountId'])] ?? '',
        category: categories[_text(tx['categoryId'])] ?? '',
        note: _text(tx['note']),
      );
      _seen[key] = (_seen[key] ?? 0) + 1;
    }
  }

  final _accounts = <String>{};
  final _categories = <(String, String)>{};

  /// 一樣的內容在帳上有幾筆。買兩杯一樣的咖啡是兩筆，不能只算一筆。
  final _seen = <String, int>{};

  @override
  _Not? row(_Read at) {
    final date = validDate(at('date'));
    if (date.isEmpty) return const _Bad(RowProblem.date);
    final amount = readNumber(at('amount'));
    if (amount == null || !(amount > 0) || !amount.isFinite) {
      return const _Bad(RowProblem.amount);
    }
    final [original, twd, fee, rate] = [
      'originalAmount',
      'twdAmount',
      'fxFee',
      'fxRate',
    ].map((key) => readNumber(at(key))).toList();
    if ([original, twd, fee, rate].any((v) => v != null && !(v >= 0)) ||
        twd != null && twd != 0 && (twd - amount).abs() > 0.001) {
      return const _Bad(RowProblem.number);
    }
    final type = _types[at('type')];
    if (type == null) return const _Bad(RowProblem.type);
    final account = at('account').trim();
    final category = at('category').trim();
    final leaf = category.split('>').last.trim();
    final key = _transactionKey(
      date: date,
      type: type,
      amount: amount,
      currency: at('currency').trim(),
      account: account,
      category: leaf,
      note: at('note'),
    );
    final left = _seen[key] ?? 0;
    if (left > 0) {
      _seen[key] = left - 1;
      return const _Same();
    }
    for (final name in [account, at('transferToAccount').trim()]) {
      if (name.isNotEmpty && !_accounts.contains(name)) newAccounts.add(name);
    }
    if (leaf.isNotEmpty &&
        !type.startsWith('transfer') &&
        !_categories.contains((type, leaf))) {
      newCategories.add(category);
    }
    return null;
  }
}

class _Accounts extends _Check {
  _Accounts(BookedData known)
    : _names = {for (final row in known.accounts) _text(row['name']).trim()};

  final Set<String> _names;

  @override
  _Not? row(_Read at) {
    final name = at('name').trim();
    if (name.isEmpty) return const _Bad(RowProblem.name);
    if (_names.contains(name)) return const _Same();
    final fee = readNumber(at('overseasFeeRate')) ?? 0;
    final balance = readNumber(at('initialBalance')) ?? 0;
    if (!balance.isFinite || !(fee >= 0 && fee <= 100)) {
      return const _Bad(RowProblem.number);
    }
    final day = at('statementClosingDay').trim();
    if (day.isNotEmpty) {
      final value = RegExp(r'^\d{1,2}$').hasMatch(day) ? int.parse(day) : 0;
      if (value < 1 || value > 31) return const _Bad(RowProblem.day);
    }
    _names.add(name);
    return null;
  }
}

class _Categories extends _Check {
  _Categories(ModuleRule module, List<CsvRow> sent, BookedData known) {
    final names = {
      for (final row in known.categories)
        _text(row['id']): _text(row['name']).trim(),
    };
    for (final row in known.categories) {
      final type = _text(row['type']), name = _text(row['name']).trim();
      final parent = names[_text(row['parentId'])];
      _seen.add((type, parent ?? '', name));
      if (parent == null) _parents.add((type, name));
    }
    for (final row in sent) {
      if (readField(module, row, 'parent').trim().isNotEmpty) continue;
      _parents.add((
        _categoryType(readField(module, row, 'type')),
        readField(module, row, 'name').trim(),
      ));
    }
  }

  final _seen = <(String, String, String)>{};
  final _parents = <(String, String)>{};

  @override
  _Not? row(_Read at) {
    final type = _categoryType(at('type'));
    final name = at('name').trim();
    final parent = at('parent').trim();
    if (type.isEmpty) return const _Bad(RowProblem.type);
    if (name.isEmpty) return const _Bad(RowProblem.name);
    if (parent.isNotEmpty && !_parents.contains((type, parent))) {
      return const _Bad(RowProblem.parent);
    }
    return _seen.add((type, parent, name)) ? null : const _Same();
  }
}

class _Stocks extends _Check {
  _Stocks(this.kind);

  final TransferKind kind;

  @override
  _Not? row(_Read at) {
    if (validDate(at('date')).isEmpty) return const _Bad(RowProblem.date);
    if (at('symbol').trim().isEmpty) return const _Bad(RowProblem.symbol);
    final trade = kind == TransferKind.stockTransactions;
    final [first, second] = [
      trade ? 'shares' : 'cashDividend',
      trade ? 'price' : 'stockDividend',
    ].map((key) => readNumber(at(key))).toList();
    if ([first, second].any((v) => v != null && !(v >= 0))) {
      return const _Bad(RowProblem.number);
    }
    final none = first == null || first == 0;
    if (!trade) {
      return none && (second == null || second == 0)
          ? const _Bad(RowProblem.empty)
          : null;
    }
    if (none || second == null) return const _Bad(RowProblem.number);
    return at('type').trim().isEmpty ? const _Bad(RowProblem.type) : null;
  }
}

/// 送得出去的列。欄位錯開的不送，錯開的內容會記到別的欄位去。
/// `fileRows` 是送出的第幾筆在檔案的第幾列。
({List<CsvRow> rows, List<int> fileRows}) sendable(CsvFile file) {
  final skip = {...file.extra};
  final rows = <CsvRow>[], fileRows = <int>[];
  for (final (index, record) in file.records.indexed) {
    if (skip.contains(record.row)) continue;
    rows.add(file.rows[index]);
    fileRows.add(record.row);
  }
  return (rows: rows, fileRows: fileRows);
}

/// 送出的第幾筆加上標題，換成檔案的列號。
int fileRowOf(int row, List<int> fileRows) =>
    row >= 2 && row - 2 < fileRows.length ? fileRows[row - 2] : row;

/// 預覽的問題換成檔案的列號，再加上沒有送出的那幾列。
Checked withFileRows(Checked checked, List<int> fileRows, List<int> extra) =>
    Checked(
      fresh: checked.fresh,
      skipped: checked.skipped,
      accounts: checked.accounts,
      categories: checked.categories,
      problems: [
        for (final (:row, :problem) in checked.problems)
          (row: fileRowOf(row, fileRows), problem: problem),
        for (final row in extra) (row: row, problem: RowProblem.extra),
      ]..sort((a, b) => a.row.compareTo(b.row)),
    );

final _formula = RegExp(r"^'*[\t\r\n]*[=+\-@]");
final _negative = RegExp(r'^-?[\d,.]+$');
final _quoted = RegExp('[",\r\n]');

/// 試算表會把 = + - @ 開頭的內容當成公式，前面加上單引號，和匯出的檔案相同。負的數字不用。
String _cell(String value) {
  final text = _formula.hasMatch(value) && !_negative.hasMatch(value)
      ? "'$value"
      : value;
  return _quoted.hasMatch(text) ? '"${text.replaceAll('"', '""')}"' : text;
}

/// 沒有匯入的那幾列，內容和原本的檔案一樣，最後多一欄原因。改好後可以直接再匯入。
String failedCsv(
  CsvFile file,
  Iterable<({int row, String reason})> errors,
  String reasonTitle,
) {
  final old = file.header.indexOf(reasonTitle);
  List<String> keep(List<String> cells) => [
    for (final (index, cell) in cells.indexed)
      if (index != old) plainCell(cell),
  ];
  final byRow = {for (final record in file.records) record.row: record.cells};
  final header = keep(file.header);
  final lines = [
    for (final (:row, :reason) in errors)
      if (byRow[row] case final cells?) (cells: keep(cells), reason: reason),
  ];
  final width = lines.fold(
    header.length,
    (most, line) => line.cells.length > most ? line.cells.length : most,
  );
  String line(List<String> cells, String last) => [
    ...cells,
    for (var i = cells.length; i < width; i++) '',
    last,
  ].map(_cell).join(',');
  return '\uFEFF${[line(header, reasonTitle), for (final (:cells, :reason) in lines) line(cells, reason)].map((line) => '$line\r\n').join()}';
}
