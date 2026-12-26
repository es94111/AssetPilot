import '../api_client.dart';

/// 後台的服務設定：寄信、報表寄送、通知辨識。讀取只要是管理員，寫入要超級管理員。
extension AdminServiceApi on ApiClient {
  /// 寄信服務慢的時候要好幾分鐘，太早放棄會不知道有沒有寄出。
  static const _mail = Duration(minutes: 10);

  /// `{ primary, fallback, configured: { smtp, resend } }`，沒有任何密碼。
  Future<Map<String, dynamic>> adminEmailProviders() =>
      getMap('/api/admin/email-providers');

  /// 真的寄一封信到目前這位管理員的信箱。回傳 `{ provider, to }`。
  Future<Map<String, dynamic>> adminSendTestEmail() =>
      _map('POST', '/api/admin/test-email', timeout: _mail);

  /// 網頁推播能不能用。
  Future<Map<String, dynamic>> adminBrowserPush() =>
      getMap('/api/push/public-key');

  /// 所有使用者的報表寄送。
  Future<List<dynamic>> adminReportSchedules() =>
      getList('/api/admin/report-schedules');

  /// [body] 帶 `clientRef` 時，同一個識別碼再送一次不會多一份。
  Future<void> adminAddReportSchedule(Map<String, dynamic> body) =>
      _map('POST', '/api/admin/report-schedules', body: body);

  Future<void> adminUpdateReportSchedule(
    String id,
    Map<String, dynamic> body,
  ) => _map('PUT', _schedule(id), body: body);

  Future<void> adminDeleteReportSchedule(String id) =>
      request('DELETE', _schedule(id));

  /// 真的寄出一次。回傳 `{ status, channels, reason }`。
  Future<Map<String, dynamic>> adminSendReport(String id) =>
      _map('POST', '${_schedule(id)}/run-now', timeout: _mail);

  /// `{ endpoint, model, enabled, version, hasApiKey, canStoreKey }`，
  /// 金鑰只說有沒有設定。
  Future<Map<String, dynamic>> adminNotificationAi() =>
      getMap('/api/admin/notification-ai');

  /// `apiKey` 沒帶是不改，null 是移除。`version` 和伺服器不同時回 409。
  Future<Map<String, dynamic>> adminSaveNotificationAi(
    Map<String, dynamic> body,
  ) => _map('PUT', '/api/admin/notification-ai', body: body);

  /// 用存好的設定送一則假的通知給辨識服務。
  Future<void> adminTestNotificationAi() => _map(
    'POST',
    '/api/admin/notification-ai',
    timeout: const Duration(minutes: 1),
  );

  static String _schedule(String id) =>
      '/api/admin/report-schedules/${Uri.encodeComponent(id)}';

  /// 回應不是物件時會丟出例外，當成不確定有沒有做完。
  Future<Map<String, dynamic>> _map(
    String method,
    String path, {
    Object? body,
    Duration? timeout,
  }) async =>
      (await request(method, path, body: body, timeout: timeout) as Map).cast();
}
