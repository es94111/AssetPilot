import '../api_client.dart';

/// 發票的端點，只給個人帳本用，共用帳本會回 403。
extension InvoicesApi on ApiClient {
  /// 伺服器和發票存摺最多談一分半鐘，等太短會把還在做的當成沒收到回應。
  static const _slow = Duration(minutes: 3);

  /// 由新到舊的一頁，一次最多 100 張。[status] 是 linked 或 unlinked，沒給就是全部。
  Future<Map<String, dynamic>> invoices({
    required int page,
    required int limit,
    String? status,
  }) => getMap(
    '/api/invoices?page=$page&limit=$limit'
    '${status == null ? '' : '&bindingStatus=$status'}',
  );

  /// 綁定、不處理、分攤一次只能改一種，回傳改好的整張發票。
  Future<Map<String, dynamic>> updateInvoice(
    String id,
    Map<String, dynamic> change,
  ) => _write('PATCH', '/api/invoices/${Uri.encodeComponent(id)}', change);

  /// [date] 那一天可以綁的支出。
  Future<Map<String, dynamic>> invoiceCandidates(String id, String date) =>
      getMap(
        '/api/invoices/${Uri.encodeComponent(id)}/candidates'
        '?date=${Uri.encodeQueryComponent(date)}',
      );

  /// `{ configured, connected, allocationMethod }`，不會回傳金鑰。
  Future<Map<String, dynamic>> invoiceSettings() =>
      getMap('/api/invoices/settings');

  /// [token] 沒給時沿用原本的金鑰。
  Future<Map<String, dynamic>> saveInvoiceSettings(
    String allocationMethod, {
    String? token,
  }) => _write('PUT', '/api/invoices/settings', {
    'allocationMethod': allocationMethod,
    'token': ?token,
  }, _slow);

  Future<Map<String, dynamic>> disconnectInvoices() =>
      _write('DELETE', '/api/invoices/settings', null, _slow);

  /// 拿 [period] 這一期的發票，回傳 `{ imported, matched }`。
  Future<Map<String, dynamic>> syncInvoices(String period) =>
      _write('POST', '/api/invoices/sync', {'period': period}, _slow);

  Future<Map<String, dynamic>> _write(
    String method,
    String path,
    Object? body, [
    Duration? timeout,
  ]) async => (await request(method, path, body: body, timeout: timeout) as Map)
      .cast<String, dynamic>();
}
