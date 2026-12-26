/// 解析 CSV，規則和網頁的 `lib/csvRows.ts` 相同，伺服器讀對帳檔也是。
library;

import '../../files/delimited_text.dart';

/// 有些地區的試算表用分號或 Tab。只看標題那一列，分得出最多欄的就是，沒有就是逗號。
String _delimiterOf(String text) {
  int width(String mark) =>
      splitRows(text, mark, most: 1).firstOrNull?.cells.length ?? 0;
  return [
    ';',
    '\t',
  ].fold(',', (best, mark) => width(mark) > width(best) ? mark : best);
}

final _guard = RegExp(r"^'(?='*[\t\r\n]*[=+\-@])");

/// 匯出時加在 = + - @ 前面的單引號要拿掉一個，匯出的檔案才能原樣匯入。
/// 內容本來就有的單引號會留下。
String plainCell(String cell) =>
    cell.startsWith("'") ? cell.replaceFirst(_guard, '') : cell;

class CsvFile {
  const CsvFile({
    required this.header,
    required this.names,
    required this.renamed,
    required this.rows,
    required this.records,
    required this.extra,
    required this.short,
    required this.broken,
  });

  /// 檔案裡原本的標題。
  final List<String> header;

  /// 用來對應欄位的名稱，不會重複。
  final List<String> names;

  /// 因為同名而改了名字的欄位。
  final List<String> renamed;
  final List<Map<String, String>> rows;

  /// 和 [rows] 一一對應：檔案的第幾列、原本的每一格。
  final List<DelimitedRow> records;

  /// 沒有標題的地方有內容，多半是內容裡的逗號沒有加引號，這時後面的欄位都錯開了。
  final List<int> extra;

  /// 比標題少了幾格的列，少的當成空白。
  final List<int> short;

  /// 引號沒有關好的第一列，沒有時是 0。
  final int broken;
}

/// 第一列是標題，其餘每一列轉成「標題 → 內容」，並記下哪幾列有問題。
CsvFile readCsv(String text) {
  final all = splitRows(text, _delimiterOf(text));
  final records = all.skip(1).toList();
  final header = [...?all.firstOrNull?.cells.map(plainCell)];
  final filled = <int>[];
  for (final DelimitedRow(:cells) in records) {
    for (final (index, cell) in cells.indexed) {
      if (cell.isEmpty) continue;
      while (filled.length <= index) {
        filled.add(0);
      }
      filled[index]++;
    }
  }
  final width = header.length > filled.length ? header.length : filled.length;
  bool titled(int index) => index < header.length && header[index].isNotEmpty;
  // 沒有標題的欄，一半以上的列都有內容才算一欄，否則是那幾列自己錯開了。
  bool real(int index) =>
      titled(index) ||
      (index < filled.length ? filled[index] : 0) * 2 > records.length;
  final names = [
    for (final (index, name) in uniqueNames(header, width).indexed)
      real(index) ? name : '',
  ];
  final last = header.lastIndexWhere((name) => name.isNotEmpty) + 1;
  List<int> at(bool Function(List<String> cells) test) => [
    for (final record in records)
      if (test(record.cells)) record.row,
  ];
  return CsvFile(
    header: header,
    records: records,
    rows: [
      for (final DelimitedRow(:cells) in records)
        {
          for (final (index, name) in names.indexed)
            if (name.isNotEmpty)
              name: index < cells.length ? plainCell(cells[index]) : '',
        },
    ],
    names: [
      for (final name in names)
        if (name.isNotEmpty) name,
    ],
    renamed: [
      for (final (index, name) in names.indexed)
        if (name.isNotEmpty && titled(index) && name != header[index]) name,
    ],
    extra: at(
      (cells) => cells.indexed.any((e) => e.$2.isNotEmpty && !real(e.$1)),
    ),
    short: at((cells) => cells.length < last),
    broken: all.where((record) => record.broken).firstOrNull?.row ?? 0,
  );
}
