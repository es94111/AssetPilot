import 'dart:convert';

/// 伺服器一次最多收這麼多筆，和 server/internal/imports 的 MaxCSVRows、
/// MaxOFXTransactions 相同。
const maxStatementRows = 20000;

/// 整個請求的上限，和 server/internal/httpapi/body.go 的 maxBody 相同。
const maxRequestBytes = 10 * 1024 * 1024;

/// 送出去的內容有多大。Big5 的檔案換成 UTF-8 以後，中文會從兩個位元組變成三個。
int bodySize(Object body) => utf8.encode(jsonEncode(body)).length;

/// 用 MB 寫，無條件進位到一位小數，才不會寫成「10 MB，最多 10 MB」。
String megabytes(int bytes) {
  final tenths = (bytes / 1024 / 1024 * 10).ceil();
  return tenths % 10 == 0 ? '${tenths ~/ 10}' : '${tenths / 10}';
}

final _trade = RegExp('<STMTTRN>', caseSensitive: false);
final _date = RegExp(r'<DTPOSTED>\s*\d{8}', caseSensitive: false);
final _amount = RegExp(r'<TRNAMT>\s*[+-]?\d', caseSensitive: false);

/// OFX 至少有幾筆交易。伺服器會略過沒有日期或金額的，這裡只算兩個都有的，不會多算。
int countOfx(String text) => text
    .split(_trade)
    .skip(1)
    .where((part) => _date.hasMatch(part) && _amount.hasMatch(part))
    .length;
