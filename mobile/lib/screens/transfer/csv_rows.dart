/// 解析 CSV，規則和網頁的 `lib/csvRows.ts` 相同，伺服器讀對帳檔也是。
library;

class CsvRecord {
  const CsvRecord(this.cells, this.row, this.broken);

  final List<String> cells;

  /// 第幾列，和試算表左邊的數字相同：空白列也算，一格裡換行不算。
  final int row;

  /// 這一列有引號沒有關好，後面的內容可能被併進來，分不清楚哪裡才是下一列。
  final bool broken;
}

/// 把文字切成一列一列，空白列不留。只有在一格最前面的引號才算開頭，
/// `24" 螢幕` 的引號就是普通的字。
List<CsvRecord> splitRecords(String text, String delimiter, {int? most}) {
  final source = (text.startsWith('\uFEFF') ? text.substring(1) : text)
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');
  const quote = 0x22, newline = 0x0A;
  final mark = delimiter.codeUnitAt(0);
  final records = <CsvRecord>[];
  var cells = <String>[];
  final field = StringBuffer();
  // 這一格目前有沒有空白以外的字。
  var inked = false;
  var row = 1;
  // 引號裡面；這一格的引號裡換過行；引號已經關了。
  var quoted = false, wrapped = false, closed = false, broken = false;
  void write(int char) {
    field.writeCharCode(char);
    if (!inked && !_blank(char)) inked = true;
  }

  void clear() {
    field.clear();
    inked = false;
  }

  void endField() {
    cells.add(field.toString().trim());
    clear();
    closed = wrapped = false;
  }

  void endRow() {
    endField();
    if (cells.length > 1 || cells[0].isNotEmpty || broken) {
      records.add(CsvRecord(cells, row, broken));
    }
    cells = [];
    broken = false;
    row++;
  }

  for (var i = 0; i < source.length; i++) {
    final char = source.codeUnitAt(i);
    if (quoted) {
      if (char == newline) wrapped = true;
      if (char != quote) {
        write(char);
      } else if (i + 1 < source.length && source.codeUnitAt(i + 1) == quote) {
        write(quote);
        i++;
      } else {
        quoted = false;
        closed = true;
      }
    } else if (char == quote && !closed && !inked) {
      quoted = true;
      clear();
    } else if (char == mark) {
      endField();
    } else if (char == newline) {
      endRow();
      if (most != null && records.length >= most) return records;
    } else {
      // 跨了好幾列的引號後面不是接著分隔符號：它關到的是別列的引號，中間幾列都被併進來了。
      if (closed && wrapped && !_blank(char)) broken = true;
      write(char);
    }
  }
  if (quoted) broken = true;
  if (field.isNotEmpty || cells.isNotEmpty || broken) endRow();
  return records;
}

bool _blank(int char) =>
    char == 0x20 ||
    char > 8 && char < 14 ||
    char > 0x7F && String.fromCharCode(char).trim().isEmpty;

/// 有些地區的試算表用分號或 Tab。只看標題那一列，分得出最多欄的就是，沒有就是逗號。
String _delimiterOf(String text) {
  int width(String mark) =>
      splitRecords(text, mark, most: 1).firstOrNull?.cells.length ?? 0;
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

/// 每一欄都有自己的名字：沒有名字的是 #5（第 5 欄），同名的後面加上 (2)、(3)。
List<String> _uniqueNames(List<String> header, int width) {
  final names = <String>[];
  final taken = {...header.where((name) => name.isNotEmpty)};
  for (var index = 0; index < width; index++) {
    final given = index < header.length ? header[index] : '';
    final name = given.isEmpty ? '#${index + 1}' : given;
    var unique = name;
    for (
      var count = 2;
      names.contains(unique) || (count > 2 && taken.contains(unique));
      count++
    ) {
      unique = '$name ($count)';
    }
    names.add(unique);
  }
  return names;
}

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
  final List<CsvRecord> records;

  /// 沒有標題的地方有內容，多半是內容裡的逗號沒有加引號，這時後面的欄位都錯開了。
  final List<int> extra;

  /// 比標題少了幾格的列，少的當成空白。
  final List<int> short;

  /// 引號沒有關好的第一列，沒有時是 0。
  final int broken;
}

/// 第一列是標題，其餘每一列轉成「標題 → 內容」，並記下哪幾列有問題。
CsvFile readCsv(String text) {
  final all = splitRecords(text, _delimiterOf(text));
  final records = all.skip(1).toList();
  final header = [...?all.firstOrNull?.cells.map(plainCell)];
  final filled = <int>[];
  for (final CsvRecord(:cells) in records) {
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
    for (final (index, name) in _uniqueNames(header, width).indexed)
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
      for (final CsvRecord(:cells) in records)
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
