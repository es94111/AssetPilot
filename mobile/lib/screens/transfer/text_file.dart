import 'dart:convert';
import 'dart:typed_data';

import 'big5_table.dart';

const _missing = 0xFFFD;

int _broken(String text) =>
    text.codeUnits.where((unit) => unit == _missing).length;

/// 把檔案內容轉成文字，規則和網頁的 `lib/textFile.ts` 相同。
///
/// 台灣的試算表與銀行常把 CSV 存成 Big5，用 UTF-8 讀會變成亂碼。有 UTF-16 記號時照
/// 記號，其他先當成 UTF-8；有無法解讀的字時和 Big5 比較，用看得懂比較多的那一個。
String decodeText(Uint8List bytes) {
  if (bytes.length >= 2) {
    if (bytes[0] == 0xFF && bytes[1] == 0xFE) return _utf16(bytes, 1, 0);
    if (bytes[0] == 0xFE && bytes[1] == 0xFF) return _utf16(bytes, 0, 1);
  }
  final text = utf8.decode(bytes, allowMalformed: true);
  final broken = _broken(text);
  if (broken == 0) return text;
  final big5 = _big5(bytes);
  return _broken(big5) < broken ? big5 : text;
}

String _utf16(Uint8List bytes, int high, int low) {
  final units = [
    for (var i = 2; i + 1 < bytes.length; i += 2)
      bytes[i + high] << 8 | bytes[i + low],
    if (bytes.length.isOdd) _missing,
  ];
  return String.fromCharCodes(units);
}

/// 這四格是一個字母加上一個聲調記號。
const _pairs = {
  1133: [0xCA, 0x304],
  1135: [0xCA, 0x30C],
  1164: [0xEA, 0x304],
  1166: [0xEA, 0x30C],
};

String _big5(Uint8List bytes) {
  final table = big5Table.runes.toList(growable: false);
  final out = <int>[];
  for (var i = 0; i < bytes.length; i++) {
    final lead = bytes[i];
    if (lead < 0x80) {
      out.add(lead);
      continue;
    }
    if (lead == 0x80 || lead == 0xFF || i + 1 == bytes.length) {
      out.add(_missing);
      continue;
    }
    final trail = bytes[i + 1];
    var rune = _missing;
    if (trail >= 0x40 && trail <= 0x7E || trail >= 0xA1 && trail <= 0xFE) {
      final at = (lead - 0x81) * 157 + trail - (trail < 0x7F ? 0x40 : 0x62);
      if (_pairs[at] case final pair?) {
        out.addAll(pair);
        i++;
        continue;
      }
      if (at >= big5First) rune = table[at - big5First];
    }
    out.add(rune);
    // 後一個位元組本身是英數字時留著，壞掉一個字不會連分隔符號一起吃掉。
    if (rune != _missing || trail >= 0x80) i++;
  }
  return String.fromCharCodes(out);
}
