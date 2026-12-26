import 'dart:convert';
import 'dart:typed_data';

import 'big5_table.dart';

const _missing = 0xfffd;

/// 讀不出來的字有幾個。
int unreadable(String text) {
  var count = 0;
  for (var i = 0; i < text.length; i++) {
    if (text.codeUnitAt(i) == _missing) count++;
  }
  return count;
}

/// 把檔案內容轉成文字。台灣的試算表與銀行常把 CSV 存成 Big5，用 UTF-8 讀會變成
/// 亂碼，每一列都匯入失敗。
///
/// 有 UTF-16 記號時照記號，其他先當成 UTF-8；有無法解讀的字時和 Big5 比較，
/// 用看得懂比較多的那一個。規則和網頁的 `decodeText` 相同。
String decodeText(Uint8List bytes) {
  if (bytes.length >= 2) {
    if (bytes[0] == 0xff && bytes[1] == 0xfe) {
      return _utf16(bytes, Endian.little);
    }
    if (bytes[0] == 0xfe && bytes[1] == 0xff) return _utf16(bytes, Endian.big);
  }
  final text = utf8.decode(bytes, allowMalformed: true);
  final lost = unreadable(text);
  if (lost == 0) return text;
  final big5 = decodeBig5(bytes);
  return unreadable(big5) < lost ? big5 : text;
}

String _utf16(Uint8List bytes, Endian endian) {
  final data = ByteData.sublistView(bytes);
  return String.fromCharCodes([
    for (var at = 2; at + 1 < bytes.length; at += 2) data.getUint16(at, endian),
    if (bytes.length.isOdd) _missing,
  ]);
}

/// 這幾個位置是一個字母加一個聲調，要寫成兩個字。
const _pairs = {
  1133: [0x00ca, 0x0304],
  1135: [0x00ca, 0x030c],
  1164: [0x00ea, 0x0304],
  1166: [0x00ea, 0x030c],
};
const _perRow = 157;
final _rows = [for (final row in big5Rows) row.runes.toList(growable: false)];

int? _big5(int pointer) {
  final row = pointer ~/ _perRow - (big5FirstLead - 0x81);
  if (row < 0 || row >= _rows.length) return null;
  final at = pointer % _perRow;
  final found = at < _rows[row].length ? _rows[row][at] : 0x20;
  return found == 0x20 ? null : found;
}

/// 照 WHATWG 編碼標準解開 Big5，和瀏覽器的結果相同。Dart 沒有內建。
String decodeBig5(Uint8List bytes) {
  final text = StringBuffer();
  var lead = 0;
  for (final byte in bytes) {
    if (lead == 0) {
      if (byte < 0x80) {
        text.writeCharCode(byte);
      } else if (byte >= 0x81 && byte <= 0xfe) {
        lead = byte;
      } else {
        text.writeCharCode(_missing);
      }
      continue;
    }
    final pointer = byte >= 0x40 && byte <= 0x7e || byte >= 0xa1 && byte <= 0xfe
        ? (lead - 0x81) * _perRow + byte - (byte < 0x7f ? 0x40 : 0x62)
        : null;
    lead = 0;
    if (_pairs[pointer] case final pair?) {
      pair.forEach(text.writeCharCode);
    } else if (pointer == null ? null : _big5(pointer) case final code?) {
      text.writeCharCode(code);
    } else {
      text.writeCharCode(_missing);
      // 後半是一般的字母或換行時留著，只壞一個字，不會吃掉下一列。
      if (byte < 0x80) text.writeCharCode(byte);
    }
  }
  if (lead != 0) text.writeCharCode(_missing);
  return text.toString();
}
