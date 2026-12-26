import 'dart:async' show Completer;
import 'dart:io' show File, FileSystemException;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../api_client.dart' show ApiException;
import '../l10n.dart';
import 'exchange_folder.dart';

/// 手機上的檔案讀不到或存不下，和伺服器無關，帳上什麼都沒有改。
///
/// 用 4xx 的 [ApiException] 表示，各頁面原本顯示錯誤的方法就會照 [message] 說，
/// 也不會當成「不確定有沒有做完」。
class FileTrouble extends ApiException {
  FileTrouble(String message) : super(400, message, code: 'local_file');
}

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

  Future<void> discard() => ExchangeFolder.remove(file);
}

/// 挑檔案和存檔案，用手機系統的畫面。測試時把 [instance] 換掉。
abstract class FileExchange {
  static FileExchange instance = PhoneFileExchange();

  /// 挑一個檔案。[extensions] 不含點，例如 `['csv', 'xlsx']`。取消時是 null，
  /// 已經有一個檔案視窗開著時也是。
  /// 讀不到時丟出 [FileTrouble]。
  ///
  /// Android 的檔案常常沒有寫對種類，所以全部都能選，拿到後要自己看 [PickedFile.name] 對不對。
  Future<PickedFile?> pick({required List<String> extensions});

  /// 請使用者選要存在哪裡，把 [file] 存過去。自己取消時是 false，存不進去時丟出 [FileTrouble]。
  /// 不管存成與否，[file] 都會刪掉。
  Future<bool> save(File file, {required String name, required String mime});
}

/// Android 用系統的「檔案」，iPhone 用「檔案」App 的畫面，都不需要權限。
/// 複製由原生程式邊讀邊寫，在 `FileExchange.kt` 與 `FileExchangeChannel.swift`。
class PhoneFileExchange implements FileExchange {
  static const channel = MethodChannel('assetpilot/files');

  @override
  Future<PickedFile?> pick({required List<String> extensions}) async {
    final target = File('${await _place()}/picked');
    try {
      final name = await channel.invokeMethod<String>('pick', {
        'to': target.path,
        'extensions': extensions,
      });
      if (name == null) {
        await ExchangeFolder.remove(target);
        return null;
      }
      final safe = safeFileName(name);
      return PickedFile(
        file: target,
        name: safe.isEmpty ? 'file' : safe,
        size: await target.length(),
      );
    } catch (error) {
      await ExchangeFolder.remove(target);
      if (_isBusy(error)) return null;
      throw _trouble(error, trKey('uiAppFileUnreadable'));
    }
  }

  @override
  Future<bool> save(
    File file, {
    required String name,
    required String mime,
  }) async {
    var from = file;
    try {
      final safe = safeFileName(name);
      // iPhone 存出去的檔名就是檔案自己的名字。
      from = await file.rename(
        '${await _place()}/${safe.isEmpty ? 'download' : safe}',
      );
      final request = {
        'from': from.path,
        'name': from.uri.pathSegments.last,
        'mime': mime.split(';').first.trim(),
      };
      while (true) {
        try {
          return await channel.invokeMethod<bool>('save', request) == true;
        } on PlatformException catch (error) {
          // 檔案可能下載了好幾分鐘，等前一個視窗關掉再問，不能丟掉。
          if (!_isBusy(error)) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
      }
    } catch (error) {
      throw _trouble(error, trKey('uiAppFileNotSaved'));
    } finally {
      await ExchangeFolder.remove(from);
      if (from.path != file.path) await ExchangeFolder.remove(file);
    }
  }

  /// 手機一次只開一個檔案視窗，前一個還沒關。
  bool _isBusy(Object error) =>
      error is PlatformException && error.code == 'busy';

  Future<String> _place() async {
    try {
      return (await ExchangeFolder.newPlace()).path;
    } on FileSystemException {
      throw FileTrouble(trKey('uiAppFileNoRoom'));
    }
  }

  FileTrouble _trouble(Object error, String otherwise) => switch (error) {
    FileTrouble() => error,
    PlatformException(code: 'no_screen') ||
    MissingPluginException() => FileTrouble(trKey('uiAppFileNoScreen')),
    _ => FileTrouble(otherwise),
  };
}

@visibleForTesting
class FakeFileExchange implements FileExchange {
  PickedFile? next;
  bool saves = true;

  /// 請使用者選位置幾次，以及他選好以前要等什麼。
  int asked = 0;
  Completer<void>? hold;
  final saved = <({String name, String mime, List<int> bytes})>[];

  @override
  Future<PickedFile?> pick({required List<String> extensions}) async => next;

  @override
  Future<bool> save(
    File file, {
    required String name,
    required String mime,
  }) async {
    asked++;
    await hold?.future;
    if (saves) {
      saved.add((name: name, mime: mime, bytes: file.readAsBytesSync()));
    }
    return saves;
  }
}
