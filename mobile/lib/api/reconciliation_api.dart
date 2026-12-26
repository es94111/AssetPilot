import '../api_client.dart';

/// 對帳的端點。比對結果留在伺服器，處理到哪裡只記在這台手機。
extension ReconciliationApi on ApiClient {
  /// 最近 20 次對帳，新的在前面。
  Future<List<Map<String, dynamic>>> reconcileSessions() async =>
      _rows(await getMap('/api/reconciliation/sessions?limit=20'), 'sessions');

  /// 一次對帳的結果：`session` 與每一筆差異 `items`。
  Future<Map<String, dynamic>> reconcileSession(String id) =>
      getMap('/api/reconciliation/sessions/${Uri.encodeComponent(id)}');

  /// 送出明細比對，回傳這一次的識別碼。筆數多時伺服器要算很久，它自己最多等五分鐘。
  Future<String> reconcileImport(Map<String, dynamic> body) async {
    final reply = await request(
      'POST',
      '/api/reconciliation/import',
      body: body,
      timeout: const Duration(minutes: 5),
    );
    return _text(reply, 'sessionId');
  }

  /// 存好的檔案格式。
  Future<List<Map<String, dynamic>>> reconcileFormats() async =>
      _rows(await getMap('/api/reconciliation/profiles'), 'profiles');

  /// 存下一種格式，同名的會被取代。回傳它的識別碼。
  Future<String> saveReconcileFormat(
    String name,
    Map<String, dynamic> format,
  ) async {
    final reply = await request(
      'POST',
      '/api/reconciliation/profiles',
      body: {'name': name, 'profile': format},
    );
    return _text(reply is Map ? reply['profile'] : null, 'id');
  }

  Future<void> deleteReconcileFormat(String id) async {
    final reply = await request(
      'DELETE',
      '/api/reconciliation/profiles?id=${Uri.encodeQueryComponent(id)}',
    );
    if (reply is! Map) throw const FormatException('reconcile');
  }
}

List<Map<String, dynamic>> _rows(Map<String, dynamic> reply, String key) => [
  for (final row in reply[key] as List) (row as Map).cast<String, dynamic>(),
];

/// 沒有這個欄位就不是伺服器的回應，例如公共 Wi-Fi 的登入頁。不能當成做好了。
String _text(Object? reply, String key) {
  final value = reply is Map ? reply[key] : null;
  if (value is String && value.isNotEmpty) return value;
  throw const FormatException('reconcile');
}
