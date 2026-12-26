/// 一列的每一格。[broken] 是引號沒有關好，後面幾列可能被併進來了。
class DelimitedRow {
  const DelimitedRow(this.cells, {this.broken = false});

  final List<String> cells;
  final bool broken;
}

const _quote = 0x22, _newline = 0x0a;

/// 沒有引號時幾乎每個字都會問，先擋掉常見的字，不用每次都建字串。
bool _isBlank(int unit) =>
    unit == 0x20 ||
    unit >= 0x09 && unit <= 0x0d ||
    unit >= 0x80 && String.fromCharCode(unit).trim().isEmpty;

/// 把文字切成一列一列，空白列不留。只有在一格最前面的引號才算開頭，
/// `24" 螢幕` 的引號就是普通的字。
///
/// 規則和網頁的 `splitRecords`、伺服器的 `parseDelimited` 相同，列數才會對得上。
/// [most] 是最多要幾列。
List<DelimitedRow> splitRows(String text, String delimiter, {int? most}) {
  final source = text
      .replaceFirst(RegExp('^\uFEFF'), '')
      .replaceAll(RegExp('\r\n?'), '\n');
  final mark = delimiter.codeUnitAt(0);
  final rows = <DelimitedRow>[];
  var cells = <String>[];
  final field = StringBuffer();
  // 這一格到目前都是空白；在引號裡面；這一格的引號裡換過行；引號已經關了。
  var blank = true, quoted = false, wrapped = false, closed = false;
  var broken = false;

  void endField() {
    cells.add(field.toString().trim());
    field.clear();
    blank = true;
    closed = wrapped = false;
  }

  void endRow() {
    endField();
    if (cells.length > 1 || cells.first.isNotEmpty || broken) {
      rows.add(DelimitedRow(cells, broken: broken));
    }
    cells = [];
    broken = false;
  }

  void write(int unit) {
    field.writeCharCode(unit);
    blank = blank && _isBlank(unit);
  }

  for (var i = 0; i < source.length; i++) {
    final unit = source.codeUnitAt(i);
    if (quoted) {
      if (unit == _newline) wrapped = true;
      if (unit != _quote) {
        write(unit);
      } else if (i + 1 < source.length && source.codeUnitAt(i + 1) == _quote) {
        write(_quote);
        i++;
      } else {
        quoted = false;
        closed = true;
      }
    } else if (unit == _quote && !closed && blank) {
      quoted = true;
      field.clear();
    } else if (unit == mark) {
      endField();
    } else if (unit == _newline) {
      endRow();
      if (most != null && rows.length >= most) return rows;
    } else {
      // 跨了好幾列的引號後面不是接著分隔符號：它關到的是別列的引號，
      // 中間幾列都被併進來了。
      if (closed && wrapped && !_isBlank(unit)) broken = true;
      write(unit);
    }
  }
  if (quoted) broken = true;
  if (field.isNotEmpty || cells.isNotEmpty || broken) endRow();
  return rows;
}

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
