import 'dart:io' show File;

import '../api_client.dart';

/// 伺服器上進行中的匯入。帳戶、分類、交易查得到，股票的查不到。
class ImportProgress {
  ImportProgress.fromJson(Map<String, dynamic> json)
    : running = json['active'] == true && json['completedAt'] == null,
      processed = (json['processed'] as num?)?.toInt() ?? 0,
      total = (json['total'] as num?)?.toInt() ?? 0,
      phase = '${json['phase'] ?? ''}';

  final bool running;
  final int processed, total;
  final String phase;
}

/// 伺服器記下的一次操作，只有筆數，沒有內容。
class OperationRecord {
  OperationRecord.fromJson(Map<dynamic, dynamic> json)
    : id = '${json['id']}',
      success = json['result'] == 'success',
      metadata = json['metadata'] is Map ? json['metadata'] as Map : const {};

  final String id;
  final bool success;
  final Map<dynamic, dynamic> metadata;

  int count(String key) => (metadata[key] as num?)?.toInt() ?? 0;

  /// 個人帳本是空字串。
  String get ledgerId => '${metadata['ledger_id'] ?? ''}';
}

/// 匯入匯出與個人資料包。帳本看 `ApiClient.inLedger`，沒有指定就是目前這一本。
extension TransferApi on ApiClient {
  /// 伺服器最多做 5 分鐘，等得比它久一點才知道結果。
  Future<dynamic> importRows(String path, List<Map<String, String>> rows) =>
      request(
        'POST',
        path,
        body: {'rows': rows, 'autoCreate': true},
        timeout: const Duration(minutes: 6),
      );

  Future<ImportProgress> importProgress() async =>
      ImportProgress.fromJson(await getMap('/api/imports/progress'));

  /// 自己最近做過的 [action]，新的在前。
  Future<List<OperationRecord>> myOperations(String action) async {
    final reply = await getMap(
      '/api/user/data-audit?action=$action&pageSize=20',
    );
    return [
      for (final row in (reply['data'] as List).whereType<Map>())
        OperationRecord.fromJson(row),
    ];
  }

  /// [from] 到 [to] 帳上的交易，用來估計匯入時會略過幾筆。
  /// 太多時不估計，回傳 null。
  Future<List<Map>?> bookedBetween(String from, String to) async {
    final items = <Map>[];
    for (var page = 1; ; page++) {
      final reply = await getMap(
        '/api/transactions?dateFrom=$from&dateTo=$to&limit=500&page=$page',
      );
      final total = (reply['total'] as num).toInt();
      if (total > 5000) return null;
      final more = (reply['items'] as List).whereType<Map>().toList();
      items.addAll(more);
      if (items.length >= total || more.isEmpty) return items;
    }
  }

  Future<DownloadedFile> exportSheet(
    String path, {
    String? from,
    String? to,
    required bool excel,
    required String fallbackName,
  }) {
    final query = [
      if (from != null) 'dateFrom=$from',
      if (to != null) 'dateTo=$to',
      if (excel) 'format=xlsx',
    ].join('&');
    return download(
      query.isEmpty ? path : '$path?$query',
      fallbackName: fallbackName,
    );
  }

  /// 個人資料包。[ledgerId] 有值時是那本共用帳本的，只有擁有者可以下載。
  /// 有照片讀不到時檔案照樣給，張數由 [onMissingPhotos] 說。
  Future<DownloadedFile> dataBundle({
    String? ledgerId,
    void Function(int received, int? total)? onProgress,
    void Function(int count)? onMissingPhotos,
  }) => download(
    ledgerId == null
        ? '/api/account/data-bundle'
        : '/api/account/data-bundle?ledgerId=${Uri.encodeQueryComponent(ledgerId)}',
    fallbackName: 'assetpilot-backup.zip',
    onProgress: onProgress,
    onHeaders: (headers) => onMissingPhotos?.call(
      int.tryParse(headers['x-assetpilot-missing-photos'] ?? '') ?? 0,
    ),
  );

  Future<dynamic> restoreDataBundle(
    File file, {
    void Function(int sent, int total)? onProgress,
  }) => upload(
    '/api/account/data-bundle',
    file,
    onProgress: onProgress,
    // 伺服器收檔案最久 20 分鐘、排隊 1 分鐘、存照片 30 分鐘。
    timeout: const Duration(minutes: 60),
  );
}
