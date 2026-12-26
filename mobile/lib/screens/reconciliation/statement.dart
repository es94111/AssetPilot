import '../../files/delimited_text.dart';

/// 明細裡認得的欄位。順序是檢查時的先後。
enum StatementColumn { date, amount, debit, credit, description, fitid }

/// 伺服器認得的日期寫法，`auto` 是自動判斷。
const statementDateFormats = [
  'auto',
  'YYYY-MM-DD',
  'YYYY/MM/DD',
  'YYYYMMDD',
  'YYYY年MM月DD日',
  'MM/DD/YYYY',
  'DD/MM/YYYY',
  'DD-MM-YYYY',
];

/// 檔案的格式：分隔符號、標題在哪裡、哪一欄是什麼、日期與正負的寫法。
class StatementFormat {
  const StatementFormat({
    this.delimiter = ',',
    this.skipRows = 0,
    this.hasHeader = true,
    this.dateFormat = 'auto',
    this.card = false,
    this.columns = const {},
  });

  /// 存在伺服器上的樣子。欄位沒有給的用預設值。
  factory StatementFormat.fromJson(Map<String, dynamic> json) {
    String text(Object? value) => value is String ? value : '';
    String or(Object? value, String other) =>
        text(value).isEmpty ? other : text(value);
    final columns = json['columns'];
    return StatementFormat(
      delimiter: or(json['delimiter'], ','),
      skipRows: (json['skipRows'] as num?)?.toInt() ?? 0,
      hasHeader: json['hasHeader'] != false,
      dateFormat: or(json['dateFormat'], 'auto'),
      card: json['amountSign'] == 'credit_card',
      columns: {
        if (columns is Map)
          for (final column in StatementColumn.values)
            if (text(columns[column.name]) case final name when name.isNotEmpty)
              column: name,
      },
    );
  }

  final String delimiter;

  /// 標題前面有幾列說明。
  final int skipRows;
  final bool hasHeader;
  final String dateFormat;

  /// 信用卡的寫法：正的是消費。銀行帳戶是負的才是支出。
  final bool card;

  /// 只放有選的欄。
  final Map<StatementColumn, String> columns;

  String column(StatementColumn column) => columns[column] ?? '';

  bool get hasAmount =>
      columns.containsKey(StatementColumn.amount) ||
      columns.containsKey(StatementColumn.debit) ||
      columns.containsKey(StatementColumn.credit);

  /// 第一筆資料前面有幾列。
  int get start => skipRows + (hasHeader ? 1 : 0);

  StatementFormat copyWith({
    String? delimiter,
    int? skipRows,
    bool? hasHeader,
    String? dateFormat,
    bool? card,
    Map<StatementColumn, String>? columns,
  }) => StatementFormat(
    delimiter: delimiter ?? this.delimiter,
    skipRows: skipRows ?? this.skipRows,
    hasHeader: hasHeader ?? this.hasHeader,
    dateFormat: dateFormat ?? this.dateFormat,
    card: card ?? this.card,
    columns: columns ?? this.columns,
  );

  Map<String, dynamic> toJson() => {
    'delimiter': delimiter,
    'skipRows': skipRows,
    'hasHeader': hasHeader,
    'dateFormat': dateFormat,
    'amountSign': card ? 'credit_card' : 'signed',
    'columns': {
      for (final MapEntry(:key, :value) in columns.entries) key.name: value,
    },
  };
}

/// 每一欄的名字。沒有名字的欄用 #1、#2，和伺服器相同，畫面上寫成「第 1 欄」。
List<String> headersOf(List<DelimitedRow> rows, StatementFormat format) {
  final body = rows.skip(format.skipRows).map((row) => row.cells);
  if (format.hasHeader) {
    return body.isEmpty
        ? const []
        : uniqueNames(body.first, widthOf(body.first, body.skip(1)));
  }
  var width = 0;
  for (final cells in body.take(50)) {
    if (cells.length > width) width = cells.length;
  }
  return [for (var index = 1; index <= width; index++) '#$index'];
}

final _dates = [
  ('YYYY-MM-DD', RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$'), (1, 2, 3)),
  ('YYYY/MM/DD', RegExp(r'^(\d{4})/(\d{1,2})/(\d{1,2})$'), (1, 2, 3)),
  ('YYYYMMDD', RegExp(r'^(\d{4})(\d{2})(\d{2})$'), (1, 2, 3)),
  ('YYYY年MM月DD日', RegExp(r'^(\d{4})年(\d{1,2})月(\d{1,2})日$'), (1, 2, 3)),
  ('MM/DD/YYYY', RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$'), (3, 1, 2)),
  ('DD/MM/YYYY', RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$'), (3, 2, 1)),
  ('DD-MM-YYYY', RegExp(r'^(\d{1,2})-(\d{1,2})-(\d{4})$'), (3, 2, 1)),
];

String _iso(int year, int month, int day) {
  final date = DateTime.utc(year, month, day);
  return year >= 100 && date.month == month && date.day == day
      ? date.toIso8601String().substring(0, 10)
      : '';
}

/// 伺服器自己讀得懂的日期。
String _plainDate(String text, String format) {
  for (final (name, pattern, (year, month, day)) in _dates) {
    if (format != 'auto' && format != name) continue;
    final found = pattern.firstMatch(text);
    if (found == null) continue;
    int at(int group) => int.parse(found[group]!);
    final date = _iso(at(year), at(month), at(day));
    if (date.isNotEmpty) return date;
  }
  return '';
}

final _time = RegExp(r'[ T]+\d{1,2}:\d{2}(:\d{2})?(\.\d+)?$');
final _dotted = RegExp(r'^(\d{2,4})\.(\d{1,2})\.(\d{1,2})$');
final _roc = RegExp(r'^(?:民國)?(\d{2,3})[/\-年](\d{1,2})[/\-月](\d{1,2})日?$');
final _rocShort = RegExp(r'^(1\d{2})(\d{2})(\d{2})$');

/// 日期，看不懂時是空字串。自動判斷時多認得民國年（115/12/24、1151224）、
/// 點分隔和後面帶時間的寫法。
String readDate(String raw, String format) {
  final text = raw.trim();
  final plain = _plainDate(text, format);
  if (plain.isNotEmpty || format != 'auto') return plain;
  final short = text
      .replaceFirst(_time, '')
      .replaceFirstMapped(_dotted, (m) => '${m[1]}/${m[2]}/${m[3]}');
  final roc = _roc.firstMatch(short) ?? _rocShort.firstMatch(short);
  if (roc != null) {
    final year = int.parse(roc[1]!);
    if (year >= 60 && year <= 199) {
      return _iso(year + 1911, int.parse(roc[2]!), int.parse(roc[3]!));
    }
  }
  return _plainDate(short, 'auto');
}

final _number = RegExp(r'^[+-]?(\d+\.?\d*|\.\d+)$');
final _exported = RegExp(r"^'(?=[=+\-@])");
final _bracketed = RegExp(r'^\((.*)\)$');
final _space = RegExp(r'\s');
final _symbol = RegExp(r'^([+-]?)[$€£¥₩]');

/// 金額，看不懂或是 0 時是 null。(120) 是負數，千分位和幣號可以有。
num? readAmount(String raw) {
  final text = raw
      .trim()
      .replaceFirst(_exported, '')
      .replaceFirstMapped(_bracketed, (m) => '-${m[1]}')
      .replaceAll(_space, '')
      .replaceFirstMapped(_symbol, (m) => m[1]!)
      .replaceAll(',', '');
  if (!_number.hasMatch(text)) return null;
  final value = num.parse(text.endsWith('.') ? '${text}0' : text);
  return value == 0 ? null : value;
}

enum RowProblem { quote, date, amount, extra }

/// 明細的一筆。
class StatementRow {
  const StatementRow({
    required this.line,
    required this.date,
    required this.amount,
    required this.description,
    required this.raw,
    this.problem,
  });

  /// 檔案裡的第幾列，空白列不算。和伺服器說的列數相同。
  final int line;
  final String date;

  /// 正的是進來的錢，負的是出去的。
  final num amount;
  final String description;
  final RowProblem? problem;
  final String raw;
}

/// 照設定讀出每一列，規則和伺服器相同。
List<StatementRow> readStatement(
  List<DelimitedRow> rows,
  StatementFormat format, {
  List<String>? headers,
}) {
  final names = headers ?? headersOf(rows, format);
  int at(StatementColumn column) {
    final name = format.column(column);
    return name.isEmpty ? -1 : names.indexOf(name);
  }

  final date = at(StatementColumn.date);
  final amount = at(StatementColumn.amount);
  final debit = at(StatementColumn.debit);
  final credit = at(StatementColumn.credit);
  final description = at(StatementColumn.description);
  final single = format.columns.containsKey(StatementColumn.amount);
  final start = format.start;
  return [
    for (final (index, row) in rows.skip(start).indexed)
      () {
        final cells = row.cells;
        String pick(int column) =>
            column >= 0 && column < cells.length ? cells[column] : '';
        final day = readDate(pick(date), format.dateFormat);
        num? value;
        if (single) {
          value = readAmount(pick(amount));
        } else if (readAmount(pick(debit)) case final out?) {
          value = -out.abs();
        } else {
          value = readAmount(pick(credit))?.abs();
        }
        if (value != null && format.card) value = -value;
        return StatementRow(
          line: start + index + 1,
          date: day,
          amount: value ?? 0,
          description: pick(description),
          problem: row.broken
              ? RowProblem.quote
              : day.isEmpty
              ? RowProblem.date
              : value == null
              ? RowProblem.amount
              : format.hasHeader && hasExtra(cells, names.length)
              ? RowProblem.extra
              : null,
          raw: cells.where((cell) => cell.isNotEmpty).join('　'),
        );
      }(),
  ];
}

enum FormatProblem {
  missingDate,
  missingAmount,
  conflictingAmount,

  /// 檔案裡沒有這一欄。
  missingColumn,
}

/// 送出以前先檢查，和伺服器的規則相同。
({FormatProblem problem, String column})? checkFormat(
  StatementFormat format,
  List<String> headers,
) {
  final columns = format.columns;
  FormatProblem? problem;
  if (!columns.containsKey(StatementColumn.date)) {
    problem = FormatProblem.missingDate;
  } else if (columns.containsKey(StatementColumn.amount) &&
      (columns.containsKey(StatementColumn.debit) ||
          columns.containsKey(StatementColumn.credit))) {
    problem = FormatProblem.conflictingAmount;
  } else if (!format.hasAmount) {
    problem = FormatProblem.missingAmount;
  }
  if (problem != null) return (problem: problem, column: '');
  for (final column in StatementColumn.values) {
    final name = format.column(column);
    if (name.isNotEmpty && !headers.contains(name)) {
      return (problem: FormatProblem.missingColumn, column: name);
    }
  }
  return null;
}

/// 要送給伺服器的內容。[lines] 是「伺服器說的第幾列 → 檔案裡的第幾列」，
/// 空的表示一樣。
typedef PreparedStatement = ({
  String content,
  StatementFormat format,
  List<int> lines,
});

String _quoted(String cell) => '"${cell.replaceAll('"', '""')}"';

/// 伺服器讀得懂時原封不動；民國年或要略過看不懂的列時，才整理成它讀得懂的樣子。
PreparedStatement prepareStatement(
  String text,
  List<DelimitedRow> rows,
  StatementFormat format,
  List<StatementRow> read,
) {
  final headers = headersOf(rows, format);
  final dateAt = headers.indexOf(format.column(StatementColumn.date));
  final kept = [
    for (final row in read)
      if (row.problem == null) row,
  ];
  List<String> cellsOf(StatementRow row) => rows[row.line - 1].cells;
  final odd = kept.any(
    (row) => _plainDate(
      (cellsOf(row).elementAtOrNull(dateAt) ?? '').trim(),
      format.dateFormat,
    ).isEmpty,
  );
  // 有標題列的檔案，選了沒有名字或同名的那一欄時，伺服器的原始標題裡找不到，
  // 要整理過再送。
  final titles = rows.elementAtOrNull(format.skipRows)?.cells ?? const [];
  final named =
      !format.hasHeader || format.columns.values.every(titles.contains);
  if (named && !odd && kept.length == read.length) {
    return (content: text, format: format, lines: const []);
  }
  // 前面補上空的列，列數才會和原本的檔案一樣。
  final before = format.start > 0 ? format.start - 1 : 0;
  final content = [
    for (var i = 0; i < before; i++) '"-"',
    headers.map(_quoted).join(','),
    for (final row in kept)
      [
        for (final (index, cell) in cellsOf(row).indexed)
          _quoted(index == dateAt ? row.date : cell),
      ].join(','),
  ].join('\n');
  final same = kept.indexed.every(
    (entry) => entry.$2.line == before + 2 + entry.$1,
  );
  return (
    content: content,
    format: format.copyWith(
      delimiter: ',',
      skipRows: before,
      hasHeader: true,
      dateFormat: 'auto',
    ),
    lines: same
        ? const []
        : [
            for (var i = 0; i <= before; i++) 0,
            for (final row in kept) row.line,
          ],
  );
}

/// 伺服器說的第幾列，換成檔案裡的第幾列。
int originalLine(List<int> lines, int line) {
  final found = line < 1 ? null : lines.elementAtOrNull(line - 1);
  return found == null || found == 0 ? line : found;
}
