import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';

/// 下載和挑選的檔案暫放的地方。備份檔有全部的帳，用完一定要刪，
/// 上次 App 中途被關掉而留下的，下次打開 App 時清掉。
class ExchangeFolder {
  ExchangeFolder._();

  static const _folder = 'file_exchange';
  static Future<Directory>? _ready;

  /// 每個測試各用自己的資料夾。
  @visibleForTesting
  static void forget() => _ready = null;

  /// 測試沒有手機的暫存資料夾，用這一個，見 `test/flutter_test_config.dart`。
  @visibleForTesting
  static Directory? fallback;

  static Future<Directory> _open() async {
    Directory base;
    try {
      base = await getTemporaryDirectory();
    } catch (_) {
      base = fallback ?? Directory.systemTemp;
    }
    final root = Directory('${base.path}/$_folder');
    if (await root.exists()) await root.delete(recursive: true);
    return root.create(recursive: true);
  }

  static Future<Directory> _root() async {
    try {
      return await (_ready ??= _open());
    } catch (_) {
      _ready = null; // 這次沒開成，下次再試
      rethrow;
    }
  }

  /// 打開 App 時呼叫，清掉上次留下的。清不掉時不影響打開，第一次用到時會再試。
  static Future<void> sweep() async {
    try {
      await _root();
    } catch (_) {}
  }

  /// 每個檔案自己一個資料夾，同名也不會互相蓋掉。
  static Future<Directory> newPlace() async {
    final random = Random.secure();
    final id = [
      for (var i = 0; i < 16; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    return Directory('${(await _root()).path}/$id').create(recursive: true);
  }

  /// 刪掉 [file]，在這裡面的連同它的資料夾一起刪。刪不掉時系統之後會自己清。
  static Future<void> remove(File file) async {
    try {
      await file.delete();
    } catch (_) {}
    if (file.parent.parent.uri.pathSegments
            .where((s) => s.isNotEmpty)
            .lastOrNull
        case _folder) {
      try {
        await file.parent.delete(recursive: true);
      } catch (_) {}
    }
  }
}

/// 可以放心拿來當檔名的文字：沒有資料夾、控制字元和各平台不能用的符號，也不會太長。
/// 全部被拿掉時是空字串。
String safeFileName(String raw) {
  var name = raw
      .split(RegExp(r'[/\\]'))
      .last
      // 後面這一段是會改變文字方向的字元，可以把 exe 看起來變成 csv。
      .replaceAll(
        RegExp(
          '[\u0000-\u001f\u007f-\u009f\u200e\u200f\u202a-\u202e\u2066-\u2069]',
        ),
        '',
      )
      .replaceAll(RegExp(r'[<>:"|?*]'), '_')
      .replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');
  const longest = 120;
  if (name.runes.length > longest) {
    final dot = name.lastIndexOf('.');
    final tail = dot > 0 && name.length - dot <= 10 ? name.substring(dot) : '';
    name = String.fromCharCodes(name.runes.take(longest - tail.length)) + tail;
  }
  return name;
}

/// `Content-Disposition` 寫的檔名，沒有或不能用時是 [fallback]。
/// `filename*` 才能正確寫中文，兩個都有時以它為準。
String fileNameFrom(String? disposition, String fallback) {
  final header = disposition ?? '';
  final wide = RegExp(
    r"(?:^|;)\s*filename\*\s*=\s*utf-8'[^']*'([^;]+)",
    caseSensitive: false,
  ).firstMatch(header)?.group(1);
  if (wide != null) {
    final name = safeFileName(_decoded(wide.trim().replaceAll('"', '')));
    if (name.isNotEmpty) return name;
  }
  final plain = RegExp(
    r'(?:^|;)\s*filename\s*=\s*(?:"((?:[^"\\]|\\.)*)"|([^;]+))',
    caseSensitive: false,
  ).firstMatch(header);
  final text =
      plain?.group(1)?.replaceAllMapped(RegExp(r'\\(.)'), (m) => m.group(1)!) ??
      plain?.group(2)?.trim();
  final name = safeFileName(_decoded(text ?? ''));
  return name.isNotEmpty ? name : safeFileName(fallback);
}

String _decoded(String text) {
  try {
    return Uri.decodeComponent(text);
  } catch (_) {
    return text; // 本來就有 % 的檔名
  }
}
