import '../../api_client.dart';
import '../../l10n.dart';

/// 自己擋下來的事，[message] 可以直接給使用者看。
class AddRefusal implements Exception {
  const AddRefusal(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 把錯誤寫成使用者看得懂的話，不露出程式的例外名稱與狀態碼。
String plainError(Object error) => switch (error) {
  AddRefusal(:final message) => message,
  ApiException(statusCode: 0) => trKey('uiAddOffline'),
  ApiException(serverOld: true) => trKey('uiAppOldServerAct'),
  ApiException(:final statusCode) when statusCode >= 500 => trKey(
    'uiAddServerBusy',
  ),
  // 伺服器用中文說明的原因最清楚；英文代碼就換成一般的說法。
  ApiException(:final message) when _readable(message) => message,
  ApiException() => trKey('uiAddRefused'),
  _ => trKey('uiAddOddReply'),
};

bool _readable(String text) =>
    text.runes.any((c) => c > 0x7f) && !text.contains('HTTP');
