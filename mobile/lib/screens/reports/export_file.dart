import 'dart:io' show File;

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../platform/file_exchange.dart';
import '../../ui/ui.dart';
import '../add/plain_error.dart';

/// 下載伺服器做好的檔案，再請使用者選要存在哪裡。內容一個字都不改，檔名用伺服器給的。
///
/// 收到的不是 [types] 其中一種（例如公共 Wi-Fi 的登入頁）就當成失敗，不能存成報表。
Future<void> exportFile(
  BuildContext context, {
  required Future<DownloadedFile> Function() download,
  required List<String> types,
}) async {
  try {
    final (:file, :name, :mime) = await download();
    final wrong = !types.any(mime.toLowerCase().contains);
    // 換了頁就不再跳出存檔的畫面。
    if (wrong || !context.mounted) {
      await _discard(file);
      if (wrong) throw FormatException(mime);
      return;
    }
    final saved = await FileExchange.instance.save(
      file,
      name: name,
      mime: mime,
    );
    if (saved && context.mounted) {
      apToast(context, trKey('uiInvestListExported'));
    }
  } catch (error) {
    if (!context.mounted) return;
    apToast(context, _reason(error), kind: ApToastKind.error);
  }
}

/// 伺服器用中文說明的原因最清楚，其他的說沒有匯出、紀錄都還在。
String _reason(Object error) => switch (error) {
  ApiException(statusCode: 0) => trKey('uiInvestListExportOffline'),
  ApiException(statusCode: >= 400 && < 500) => plainError(error),
  _ => trKey('uiInvestListExportFailed'),
};

Future<void> _discard(File file) async {
  try {
    await file.delete();
  } catch (_) {
    // 系統會自己清暫存資料夾。
  }
}
