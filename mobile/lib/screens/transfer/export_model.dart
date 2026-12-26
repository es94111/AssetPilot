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

/// 下載一個檔案，再請使用者選要存在哪裡。自己取消時是 false。
Future<bool> downloadAndSave(Future<DownloadedFile> download) async {
  final got = await download;
  return FileExchange.instance.save(got.file, name: got.name, mime: got.mime);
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
        api.inLedger(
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
