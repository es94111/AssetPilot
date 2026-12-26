/// 匯出目前篩選的結果。欄位、順序與寫法和網頁的 `exportCsv.ts` 一字不差，
/// 兩邊用同一份 `shared/design/transactions-csv-cases.json` 測試。
library;

import '../../models.dart';

const _columns = [
  '日期',
  '類型',
  '分類',
  '金額',
  '幣別',
  '原始金額',
  '匯率',
  '台幣金額',
  '匯兌手續費',
  '帳戶',
  '轉入帳戶',
  '排除統計',
  '標籤',
  '備註',
  '手續費原交易',
];

const _types = {
  'income': '收入',
  'expense': '支出',
  'transfer_out': '轉出',
  'transfer_in': '轉入',
};

/// 匯出用得到的內容。伺服器一列有七十幾個欄位，幾萬筆全部留著手機會不夠用。
class TxCsvRow {
  TxCsvRow.fromJson(Map<dynamic, dynamic> json)
    : id = _text(json['id']),
      _type = _text(json['type']),
      _date = _text(json['date']),
      _amount = _number(json['amount']),
      _original = _number(json['originalAmount']),
      _currency = _text(json['currency'], or: 'TWD'),
      _rate = _text(json['fxRate'], or: '1'),
      _fee = _number(json['fxFee']),
      _category = _text(json['categoryId']),
      _account = _text(json['accountId']),
      _to = _text(json['toAccountId']),
      _note = _text(json['note']),
      _linked = _text(json['linkedId']),
      _excluded = _on(json['excludeFromStats']),
      _isFee = _on(json['isFxFee']),
      _tags = [
        for (final tag in json['tags'] as List? ?? const [])
          _text((tag as Map)['name']),
      ]..sort();

  final String id;
  final String _type, _date, _currency, _rate;
  final String _category, _account, _to, _note, _linked;
  final num _amount, _original, _fee;
  final bool _excluded, _isFee;
  final List<String> _tags;

  num get _paid => _original == 0 ? _amount : _original;
}

/// 每一列的文字，含換行。第一列是標題，最前面有 BOM，試算表才認得出中文。
Iterable<String> txCsvLines(
  List<TxCsvRow> rows, {
  required List<Account> accounts,
  required List<Category> categories,
}) sync* {
  final accountNames = {for (final item in accounts) item.id: item.name};
  final parents = {
    for (final item in categories)
      if (item.parentId.isEmpty) item.id: item.name,
  };
  final paths = {
    ...parents,
    for (final item in categories)
      if (parents[item.parentId] case final parent?)
        item.id: '$parent > ${item.name}',
  };
  final byId = {for (final row in rows) row.id: row};
  yield '\ufeff${_line(_columns)}';
  for (final row in rows) {
    final main = row._isFee ? byId[row._linked] : null;
    yield _line([
      row._date,
      _types[row._type] ?? row._type,
      if (row._type == 'transfer_in' || row._type == 'transfer_out')
        ''
      else
        paths[row._category] ?? '',
      row._amount,
      row._currency,
      row._paid,
      row._rate,
      row._amount,
      row._fee,
      accountNames[row._account] ?? '',
      accountNames[row._to] ?? '',
      row._excluded ? '是' : '否',
      row._tags.join('|').ifEmpty('[]'),
      row._note,
      if (!row._isFee)
        ''
      else if (main == null)
        '是'
      else
        '${main._currency} ${_plain(main._paid)}',
    ]);
  }
}

String _line(List<Object> cells) => '${cells.map(_cell).join(',')}\r\n';

final _formula = RegExp("^'*[\\t\\r\\n]*[=+\\-@]");
final _special = RegExp('[",\\r\\n]');

/// 試算表會把 = + - @ 開頭的內容當成公式，前面加上單引號。數字不用。
String _cell(Object value) {
  if (value is num) return _plain(value);
  var text = value as String;
  if (_formula.hasMatch(text)) text = "'$text";
  return _special.hasMatch(text) ? '"${text.replaceAll('"', '""')}"' : text;
}

/// 整數不寫成 `629.0`，和網頁的數字寫法相同。
String _plain(num value) =>
    value is double && value == value.truncateToDouble() && value.abs() < 1e21
    ? value.toStringAsFixed(0).replaceFirst(RegExp(r'^-0$'), '0')
    : '$value';

num _number(Object? value) => switch (value) {
  num() => value,
  String() => num.tryParse(value) ?? 0,
  _ => 0,
};

String _text(Object? value, {String or = ''}) => '${value ?? ''}'.ifEmpty(or);

bool _on(Object? value) => value == true || value is num && value != 0;

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
