import 'package:flutter/foundation.dart';

import '../api_client.dart';

/// 後台的登入紀錄、操作紀錄、金鑰輪替與網站憑證。
///
/// 回應不是預期的格式時直接丟出錯誤，畫面才會說「不確定」，不會當成做好了。
extension AdminSecurityApi on ApiClient {
  static const _logins = '/api/admin/login-audit';
  static const _audit = '/api/admin/data-audit';
  static const _keys = '/api/admin/keyring-rotation';
  static const _certs = '/api/admin/certs';

  /// 測試時換掉下載。
  @visibleForTesting
  static Future<DownloadedFile> Function(String path)? testDownload;

  Future<Map<String, dynamic>> _sendMap(
    String method,
    String path, [
    Object? body,
  ]) async =>
      (await request(method, path, body: body) as Map).cast<String, dynamic>();

  /// 最近 500 筆。[mine] 時只有自己以管理員身分登入的。
  Future<List<dynamic>> adminLogins({bool mine = false}) async =>
      (await getMap('$_logins?scope=${mine ? 'admin-self' : 'all'}'))['logs']
          as List;

  /// 回傳真的刪了幾筆。
  Future<int> adminDeleteLogins(List<String> ids) async {
    final reply = ids.length == 1
        ? await _sendMap(
            'DELETE',
            '$_logins/${Uri.encodeComponent(ids.single)}',
          )
        : await _sendMap('POST', '$_logins/batch-delete', {
            'ids': ids,
            'confirm': 'DELETE_LOGIN_AUDIT_LOGS',
          });
    return (reply['deleted'] as num).toInt();
  }

  static String _query(Map<String, String> params) =>
      params.isEmpty ? '' : '?${Uri(queryParameters: params).query}';

  Future<Map<String, dynamic>> adminAudit(Map<String, String> params) =>
      getMap('$_audit${_query(params)}');

  Future<DownloadedFile> adminExportAudit(Map<String, String> params) {
    final path = '$_audit/export${_query(params)}';
    return testDownload?.call(path) ??
        download(path, fallbackName: 'audit-log.csv');
  }

  Future<String> adminAuditRetention() async =>
      (await getMap('$_audit/retention'))['retention_days'] as String;

  Future<String> adminSetAuditRetention(String days) async =>
      (await _sendMap('PUT', '$_audit/retention', {
            'retention_days': days,
          }))['retention_days']
          as String;

  /// 回傳 `{ deleted, cutoff }`。
  Future<Map<String, dynamic>> adminPurgeAudit() => _sendMap(
    'POST',
    '$_audit/purge',
    {'confirm': 'PURGE_EXPIRED_AUDIT_LOGS'},
  );

  Future<Map<String, dynamic>> adminKeys() => getMap(_keys);

  static Map<String, dynamic> _status(Map<String, dynamic> reply) =>
      (reply['status'] as Map).cast<String, dynamic>();

  /// 存好後回傳最新的狀態。
  Future<Map<String, dynamic>> adminSaveKeys(Map<String, dynamic> body) async =>
      _status(await _sendMap('PUT', _keys, body));

  Future<Map<String, dynamic>> adminPauseKey(
    String purpose, {
    required bool pause,
  }) async => _status(
    await _sendMap('POST', _keys, {
      'purpose': purpose,
      'action': pause ? 'pause' : 'resume',
    }),
  );

  Future<Map<String, dynamic>> adminCerts() => getMap(_certs);

  /// 只給其中一個時，伺服器會和已經放著的另一個核對。
  Future<void> adminDeployCert({String? cert, String? key}) =>
      _sendMap('POST', '$_certs/origin', {'cert': ?cert, 'key': ?key});

  Future<void> adminDeployCa(String cert) =>
      _sendMap('POST', '$_certs/origin/ca', {'cert': cert});

  Future<void> adminDeleteCert() =>
      _sendMap('DELETE', '$_certs/origin?target=cert');

  Future<void> adminDeleteCertKey() =>
      _sendMap('DELETE', '$_certs/origin?target=key&confirm=DELETE_ORIGIN_KEY');

  Future<void> adminDeleteCa() => _sendMap('DELETE', '$_certs/origin/ca');
}
