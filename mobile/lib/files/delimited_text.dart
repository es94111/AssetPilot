/// 一列的每一格。
class DelimitedRow {
  const DelimitedRow(this.cells, {required this.row, this.broken = false});

  final List<String> cells;

  /// 第幾列，和試算表左邊的數字相同：空白列也算，一格裡換行不算。
  final int row;

  /// 這一列有引號沒有關好，後面的內容可能被併進來，分不清楚哪裡才是下一列。
  final bool broken;
}

/// 把文字切成一列一列，空白列不留。只有在一格最前面的引號才算開頭，
/// `24" 螢幕` 的引號就是普通的字。
///
/// 規則和網頁的 `lib/csvRows.ts`、伺服器的 `parseDelimited` 相同，列數才會對得上。
/// [most] 是最多要幾列。
List<DelimitedRow> splitRows(String text, String delimiter, {int? most}) {
  final source = (text.startsWith('\uFEFF') ? text.substring(1) : text)
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');
  const quote = 0x22, newline = 0x0A;
  final mark = delimiter.codeUnitAt(0);
  final records = <DelimitedRow>[];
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
      records.add(DelimitedRow(cells, row: row, broken: broken));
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

/// 比標題多出來的那幾格有內容。
bool hasExtra(List<String> cells, int width) =>
    cells.skip(width).any((cell) => cell.isNotEmpty);

/// 一半以上的列都比標題寬時，是標題少寫了，不是哪一列出錯。
int widthOf(List<String> header, Iterable<List<String>> body) {
  var all = 0, wider = 0, widest = 0;
  for (final cells in body) {
    all++;
    if (!hasExtra(cells, header.length)) continue;
    wider++;
    final width = cells.lastIndexWhere((cell) => cell.isNotEmpty) + 1;
    if (width > widest) widest = width;
  }
  return wider * 2 > all ? widest : header.length;
}

/// 每一欄都有自己的名字：沒有名字的是 #5（第 5 欄），同名的後面加上 (2)、(3)。
List<String> uniqueNames(List<String> header, int width) {
  final names = <String>[];
  final taken = {
    for (final name in header)
      if (name.isNotEmpty) name,
  };
  for (var index = 0; index < width; index++) {
    final own = index < header.length ? header[index] : '';
    final name = own.isEmpty ? '#${index + 1}' : own;
    var unique = name;
    for (
      var count = 2;
      names.contains(unique) || count > 2 && taken.contains(unique);
      count++
    ) {
      unique = '$name ($count)';
    }
    names.add(unique);
  }
  return names;
}
