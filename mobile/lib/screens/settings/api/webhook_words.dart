import '../../../api/connect_api.dart';
import '../../../l10n.dart';
import '../connect/connect_words.dart';

/// Webhook 會通知的事，勾選時的說法。順序和伺服器相同。
const List<ConnectOption> hookEvents = [
  ('transaction.created', 'uiApiHookCreated'),
  ('transaction.updated', 'uiApiHookUpdated'),
  ('transaction.deleted', 'uiApiHookDeleted'),
];

/// 列在紀錄裡的說法。
const List<ConnectOption> hookEventNames = [
  ('transaction.created', 'settingsApiIntegrationEventCreated'),
  ('transaction.updated', 'settingsApiIntegrationEventUpdated'),
  ('transaction.deleted', 'settingsApiIntegrationEventDeleted'),
];

String hookStatus(Webhook hook) {
  if (hook.failing) {
    return trKey('uiApiHookBad', {'time': connectWhen(hook.lastFailureAt!)});
  }
  return switch (hook.lastSuccessAt) {
    final at? => trKey('uiApiHookOk', {'time': connectWhen(at)}),
    null => trKey('uiApiHookNever'),
  };
}

/// 沒送到的原因，換成看得懂的話。伺服器存的是 HTTP 狀態碼或程式的英文訊息，
/// 狀態碼優先。規則和網頁的 `connect/reason.ts` 相同。
String hookReasonKey(int code, String error) {
  if (code >= 300 && code < 400) return 'uiApiHookWhyRedirect';
  if (code == 401 || code == 403) return 'uiApiHookWhyRefused';
  if (code == 404 || code == 410) return 'uiApiHookWhyMissing';
  if (code == 408 || error.contains('逾時')) return 'uiApiHookWhySlow';
  if (code >= 400 && code < 500) return 'uiApiHookWhyRejected';
  if (code >= 500) return 'uiApiHookWhyBroken';
  if (RegExp('停用|訂閱已不存在').hasMatch(error)) return 'uiApiHookWhyStopped';
  if (error.contains('密鑰')) return 'uiApiHookWhySecret';
  if (RegExp('非公開位址|投遞前驗證').hasMatch(error)) return 'uiApiHookWhyPrivate';
  if (error.contains('無法解析')) return 'uiApiHookWhyHost';
  if (RegExp('x509|certificate|tls', caseSensitive: false).hasMatch(error)) {
    return 'uiApiHookWhyCertificate';
  }
  return 'uiApiHookWhyUnreachable';
}

/// 畫面上輸入的網址 [typed] 是不是伺服器存的 [saved]。伺服器會整理網址，
/// 例如補上最後的斜線、把中文網域換成 xn-- 開頭的寫法。
bool sameHookUrl(String typed, String saved) {
  final a = Uri.tryParse(typed), b = Uri.tryParse(saved);
  if (a == null || b == null) return false;
  String path(Uri uri) => uri.path.isEmpty ? '/' : uri.path;
  return a.port == b.port &&
      path(a) == path(b) &&
      a.query == b.query &&
      (a.host == b.host || a.host.contains('%') && b.host.contains('xn--'));
}
