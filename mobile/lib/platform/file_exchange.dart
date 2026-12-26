import 'dart:io' show File;

import 'package:flutter/foundation.dart';

/// 使用者挑的檔案。內容在 App 的暫存資料夾，用完要呼叫 [discard]。
class PickedFile {
  const PickedFile({
    required this.file,
    required this.name,
    required this.size,
  });

  final File file;

  /// 原本的檔名，含副檔名。
  final String name;
  final int size;

  Future<void> discard() async {
    try {
      await file.delete();
    } catch (_) {
      // 系統會自己清暫存資料夾。
    }
  }
}

/// 挑檔案和存檔案，用手機系統的畫面。測試時把 [instance] 換掉。
abstract class FileExchange {
  static FileExchange instance = _NotReady();

  /// 挑一個檔案。[extensions] 不含點，例如 `['csv', 'xlsx']`。取消時是 null。
  Future<PickedFile?> pick({required List<String> extensions});

  /// 請使用者選要存在哪裡，把 [file] 存過去。自己取消時是 false。
  /// 不管存成與否，[file] 都會刪掉。
  Future<bool> save(File file, {required String name, required String mime});
}

class _NotReady implements FileExchange {
  @override
  Future<PickedFile?> pick({required List<String> extensions}) =>
      throw UnimplementedError();

  @override
  Future<bool> save(File file, {required String name, required String mime}) =>
      throw UnimplementedError();
}

@visibleForTesting
class FakeFileExchange implements FileExchange {
  PickedFile? next;
  bool saves = true;
  final saved = <({String name, String mime, List<int> bytes})>[];

  @override
  Future<PickedFile?> pick({required List<String> extensions}) async => next;

  @override
  Future<bool> save(
    File file, {
    required String name,
    required String mime,
  }) async {
    if (saves) {
      saved.add((name: name, mime: mime, bytes: file.readAsBytesSync()));
    }
    return saves;
  }
}
