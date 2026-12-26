import 'import_modules.dart';

/// 對應欄位，規則照網頁的 `importing/mapping.ts`。
typedef CsvRow = Map<String, String>;

/// 欄位 → 檔案的哪一欄，空字串是不使用。`=支出` 這種是每一列都填同一個值。
typedef FieldMap = Map<String, String>;

const fixedValue = '=';

/// 每三位一個逗號的寫法。
final grouped = RegExp(r'^[+-]?\d{1,3}(?:,\d{3})+(?:\.\d*)?$');

String _exact(FieldRule field, Iterable<String> headers) =>
    field.inOrder.where(headers.contains).firstOrNull ?? '';

/// 先找名稱一樣的，剩下的欄才用猜的，一欄只用一次。
FieldMap guessMapping(ModuleRule module, List<String> headers) {
  final mapping = {
    for (final field in module.fields) field.key: _exact(field, headers),
  };
  final used = {...mapping.values.where((name) => name.isNotEmpty)};
  for (final field in module.fields) {
    final like = field.like;
    if (mapping[field.key]!.isNotEmpty || like == null) continue;
    final found = headers
        .where(
          (name) =>
              name.isNotEmpty && !used.contains(name) && like.hasMatch(name),
        )
        .firstOrNull;
    if (found == null) continue;
    mapping[field.key] = found;
    used.add(found);
  }
  return mapping;
}

/// 這個檔案是哪一種資料。名稱完全符合的欄位越多越像，都不像時當成交易。
TransferKind guessModule(List<String> headers) {
  var best = TransferKind.transactions;
  var most = 0;
  for (final module in transferModules) {
    bool hit(FieldRule field) => _exact(field, headers).isNotEmpty;
    if (!module.fields.where((field) => field.required).every(hit)) continue;
    final score = 10 + module.fields.where(hit).length;
    if (score > most) (best, most) = (module.kind, score);
  }
  return best;
}

List<FieldRule> missingFields(ModuleRule module, FieldMap mapping) => [
  for (final field in module.fields)
    if (field.required && (mapping[field.key] ?? '').isEmpty) field,
];

RegExp _whole(String words) => RegExp('^($words)\$', caseSensitive: false);
final _kinds = [
  ('支出', _whole('支出|expenses?|out|費用')),
  ('收入', _whole('收入|incomes?|in')),
  ('轉出', _whole('轉出|transfer[ _-]?out')),
  ('轉入', _whole('轉入|transfer[ _-]?in')),
];
String _kindOf(String text) =>
    _kinds.where((kind) => kind.$2.hasMatch(text.trim())).firstOrNull?.$1 ??
    text;

final _looksRoc = RegExp(r'^\s*(民國\d{2,3}|1\d{2})[/\-.年]|^\s*1\d{6}\s*$');
final _clock = RegExp(r'[ T]+\d{1,2}:\d{2}(:\d{2})?(\.\d+)?$');
final _dots = RegExp(r'^(\d{2,4})\.(\d{1,2})\.(\d{1,2})$');
final _roc = RegExp(r'^(?:民國)?(\d{2,3})[/\-年](\d{1,2})[/\-月](\d{1,2})日?$');
final _rocPlain = RegExp(r'^(1\d{2})(\d{2})(\d{2})$');

/// 民國年換成西元，其他寫法交給伺服器判斷，不替人猜月份和日期的順序。
String _dateOf(String text) {
  if (!_looksRoc.hasMatch(text)) return text;
  final short = text
      .trim()
      .replaceFirst(_clock, '')
      .replaceFirstMapped(_dots, (m) => '${m[1]}/${m[2]}/${m[3]}');
  final found = _roc.firstMatch(short) ?? _rocPlain.firstMatch(short);
  if (found == null) return text;
  final [year, month, day] = [
    1,
    2,
    3,
  ].map((i) => int.parse(found[i]!)).toList();
  if (year < 60 || year > 199) return text;
  return isoDate(year + 1911, month, day) ?? text;
}

/// 沒有這一天時是 null，例如 2 月 30 日。
String? isoDate(int year, int month, int day) {
  final date = DateTime.utc(year, month, day);
  if (date.month != month || date.day != day) return null;
  String pad(int value, int width) => '$value'.padLeft(width, '0');
  return '${pad(year, 4)}-${pad(month, 2)}-${pad(day, 2)}';
}

const _plainNumbers = {
  'shares',
  'price',
  'fee',
  'tax',
  'cashDividend',
  'stockDividend',
};

/// 照對應整理成伺服器認得的欄位。檔案原本就用伺服器的欄名時內容不變，沒有對應到的
/// 欄位也照樣送出，自己匯出的檔案才還原得完整。
List<CsvRow> mapRows(ModuleRule module, List<CsvRow> rows, FieldMap mapping) {
  final headers = rows.firstOrNull?.keys ?? const <String>[];
  final moves = [
    for (final field in module.fields)
      if ((mapping[field.key] ?? '') case final from
          when from != _exact(field, headers))
        (field, from),
  ];
  String? kindAt;
  if (module.kind == TransferKind.transactions) {
    final type = module.field('type');
    final from = mapping['type'] ?? '';
    kindAt = type.names.contains(from) ? from : type.title;
  }
  final numbers = [
    for (final field in module.fields)
      if (_plainNumbers.contains(field.key)) ...field.names,
  ];
  return [for (final row in rows) _mapRow(row, moves, kindAt, numbers)];
}

CsvRow _mapRow(
  CsvRow row,
  List<(FieldRule, String)> moves,
  String? kindAt,
  List<String> numbers,
) {
  final next = {...row};
  // 先清掉要換的欄位原本的內容，再填新的，兩欄對調時才不會互相蓋掉。
  for (final (field, _) in moves) {
    field.names.forEach(next.remove);
  }
  for (final (field, from) in moves) {
    if (from.isEmpty) continue;
    next[field.title] = from.startsWith(fixedValue)
        ? from.substring(1)
        : row[from] ?? '';
  }
  void change(String name, String Function(String text) edit) {
    final text = next[name];
    if (text != null && text.isNotEmpty) next[name] = edit(text);
  }

  if (kindAt != null) change(kindAt, _kindOf);
  // 股票的匯入不收千分位逗號，位置正確的才拿掉。
  for (final name in numbers) {
    change(
      name,
      (text) => grouped.hasMatch(text) ? text.replaceAll(',', '') : text,
    );
  }
  change('日期', _dateOf);
  change('date', _dateOf);
  return next;
}

/// 讀整理過的一列，找第一個有內容的欄名，順序和伺服器相同（英文的先）。
String readField(ModuleRule module, CsvRow row, String key) {
  for (final name in module.field(key).inOrder) {
    final text = row[name];
    if (text != null && text.isNotEmpty) return text;
  }
  return '';
}
