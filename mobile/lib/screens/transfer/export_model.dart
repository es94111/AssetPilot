import 'dart:io' show File;

import 'package:flutter/foundation.dart';

import '../../api/transfer_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../platform/file_exchange.dart';
import '../add/plain_error.dart';
import '../plan/plan_save.dart' show planUncertain;
import 'import_modules.dart';

/// 一次匯出的結果。換了帳本，上一本的就不再顯示。
typedef ExportOutcome = ({String ledgerId, bool good, String text});

/// 下載一個檔案，再請使用者選要存在哪裡。回傳有沒有存；下載時換了人就不存。
Future<bool> downloadAndSave(Future<DownloadedFile> Function() download) async {
  final api = ApiClient.instance;
  final login = api.loginCount;
  final got = await download();
  if (!api.isLoggedIn || login != api.loginCount) {
    await _delete(got.file);
    return false;
  }
  // 公共 Wi-Fi 的登入頁也是 200，不能存成檔案說匯出好了。
  if (got.mime.contains('text/html')) {
    await _delete(got.file);
    throw const FormatException('Not a file');
  }
  return FileExchange.instance.save(got.file, name: got.name, mime: got.mime);
}

Future<void> _delete(File file) async {
  try {
    await file.delete();
  } catch (_) {
    // 系統會自己清暫存資料夾。
  }
}

/// 沒有下載成功的說法。伺服器拒絕時照它的說明，其他的用 [other]。
String downloadError(Object error, String other) =>
    error is ApiException && !planUncertain(error) ? plainError(error) : other;

/// 匯出成試算表：選好的期間和格式，換帳本時留著。
class ExportModel extends ChangeNotifier {
  DateTime? from, to;
  bool excel = false;
  TransferKind? busy;
  ExportOutcome? outcome;
  bool _disposed = false;

  bool get backwards => from != null && to != null && from!.isAfter(to!);

  void change(VoidCallback edit) {
    edit();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> save(ModuleRule module, String ledgerId) async {
    if (busy != null || backwards) return;
    final name = module.kind.label;
    void say(bool good, String text) =>
        outcome = (ledgerId: ledgerId, good: good, text: text);
    busy = module.kind;
    outcome = null;
    notifyListeners();
    try {
      final api = ApiClient.instance;
      final today = LedgerDate.ymd(LedgerClock.today()).replaceAll('-', '');
      final saved = await downloadAndSave(
        () => api.inLedger(
          ledgerId,
          () => api.exportSheet(
            module.exportPath,
            from: module.dated && from != null ? LedgerDate.ymd(from!) : null,
            to: module.dated && to != null ? LedgerDate.ymd(to!) : null,
            excel: excel,
            fallbackName:
                '${module.kind.name}-$today.${excel ? 'xlsx' : 'csv'}',
          ),
        ),
      );
      if (saved) say(true, trKey('uiAppTransferExported', {'name': name}));
    } catch (error) {
      say(
        false,
        downloadError(error, trKey('uiTransferExportFailed', {'name': name})),
      );
    }
    busy = null;
    if (!_disposed) notifyListeners();
  }
}
