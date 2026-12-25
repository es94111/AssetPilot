import 'dart:convert';

import '../api_client.dart';
import 'offline_draft_core.dart';

/// 送出離線草稿要用到的伺服器動作，測試可以換掉。
abstract class OfflineDraftApi {
  Future<Map<String, dynamic>> transfer(Map<String, dynamic> body);

  Future<Map<String, dynamic>> createTransaction(Map<String, dynamic> body);

  Future<void> updateTransaction(String id, Map<String, dynamic> body);

  Future<void> deleteTransaction(String id);

  Future<void> uploadTransactionPhotos(
    String transactionId,
    List<String> paths,
  );
}

class ServerDraftApi implements OfflineDraftApi {
  const ServerDraftApi();

  @override
  Future<Map<String, dynamic>> transfer(Map<String, dynamic> body) =>
      ApiClient.instance.transfer(body);

  @override
  Future<Map<String, dynamic>> createTransaction(Map<String, dynamic> body) =>
      ApiClient.instance.createTransaction(body);

  @override
  Future<void> updateTransaction(String id, Map<String, dynamic> body) =>
      ApiClient.instance.updateTransaction(id, body);

  @override
  Future<void> deleteTransaction(String id) =>
      ApiClient.instance.deleteTransaction(id);

  @override
  Future<void> uploadTransactionPhotos(
    String transactionId,
    List<String> paths,
  ) async {
    await ApiClient.instance.uploadTransactionPhotos(transactionId, paths);
  }
}

/// 草稿屬於誰、哪本帳。
typedef DraftPlace = ({String owner, String ledgerId});

class ServerSendContext implements DraftSendContext {
  const ServerSendContext(this.ledgerId);

  final String ledgerId;

  @override
  bool get isLoggedIn => ApiClient.instance.isLoggedIn;

  @override
  String get activeLedgerId => ApiClient.instance.activeLedgerId;

  @override
  Future<bool> refreshLedgerReadOnly() =>
      ApiClient.instance.isLedgerReadOnly(ledgerId);
}

/// 草稿送出結果。
enum DraftSubmitOutcome {
  /// 後端已確認入帳。
  synced,

  /// 交易已入帳，但照片仍待補上傳。
  postedPhotoPending,

  /// 暫時性失敗，稍後自動重試。
  retryLater,

  /// 失敗且需使用者決定（重試／修改／捨棄）。
  failed,

  /// 草稿已不存在。
  missing,
}

class DraftSubmitResult {
  final DraftSubmitOutcome outcome;
  final String message;

  /// 失敗是否值得再次嘗試（4xx 驗證錯誤為 false）。
  final bool retryable;

  /// 交易已入帳但附件尚未成功上傳的照片數。
  final int pendingPhotoCount;

  const DraftSubmitResult({
    required this.outcome,
    required this.message,
    this.retryable = false,
    this.pendingPhotoCount = 0,
  });

  bool get isSynced => outcome == DraftSubmitOutcome.synced;

  bool get isPostedWithPendingPhotos =>
      outcome == DraftSubmitOutcome.postedPhotoPending;
}

/// [known] 是確定帳上就是 [now]。不確定而且前後送過不同的內容時，兩種都有可能。
Map<String, dynamic>? mergeSent(
  Map<String, dynamic>? before,
  Map<String, dynamic>? now, {
  bool known = false,
}) => now == null
    ? before
    : known || before == null || jsonEncode(before) == jsonEncode(now)
    ? now
    : const {};

/// 轉帳沒有「用新內容更新」。內容改過時，先找出帳上那一筆刪掉再重記。
/// 用同一個識別碼送，沒記過的會先記起來，所以一定找得到，最後也只會有一筆。
Future<void> resendTransfer(
  OfflineDraftApi api,
  OfflineDraft draft,
  Map<String, dynamic> body,
) async {
  final reply = await api.transfer(body);
  if (!draft.changedSinceSent) return;
  final out = reply['transferOut'];
  final id = out is Map ? '${out['id'] ?? ''}' : '';
  if (id.isEmpty) throw StateError('Transfer response did not include an ID');
  try {
    await api.deleteTransaction(id);
  } on ApiException catch (e) {
    if (e.statusCode != 404) rethrow;
  }
  await api.transfer(body);
}
