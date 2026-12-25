// 離線草稿測試共用的草稿與假的送出。
import 'package:assetpilot/offline/offline_draft_core.dart';
import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/offline/offline_draft_store.dart';
import 'package:flutter_test/flutter_test.dart';

/// 假設已經登入、在個人帳本。
class DraftContext implements DraftSendContext {
  DraftContext({this.readOnly = false});

  final bool readOnly;

  @override
  bool get isLoggedIn => true;

  @override
  String get activeLedgerId => '';

  @override
  Future<bool> refreshLedgerReadOnly() async => readOnly;
}

/// 記下送出的內容。[answer] 丟出錯誤就是沒有送成功。
class DraftApi implements OfflineDraftApi {
  Object? Function(Map<String, dynamic> body)? answer;
  Object? uploadError;
  final created = <Map<String, dynamic>>[];
  final uploaded = <String>[];

  @override
  Future<Map<String, dynamic>> createTransaction(
    Map<String, dynamic> body,
  ) async {
    created.add(body);
    final error = answer?.call(body);
    if (error != null) throw error;
    return {'id': 'created-${created.length}', 'inserted': true};
  }

  @override
  Future<Map<String, dynamic>> transfer(Map<String, dynamic> body) async {
    final id = (await createTransaction(body))['id'];
    return {
      'transferOut': {'id': id},
    };
  }

  /// 改過與刪掉的交易。
  final updated = <String, Map<String, dynamic>>{};
  final deleted = <String>[];

  @override
  Future<void> updateTransaction(String id, Map<String, dynamic> body) async =>
      updated[id] = body;

  @override
  Future<void> deleteTransaction(String id) async => deleted.add(id);

  @override
  Future<void> uploadTransactionPhotos(String id, List<String> paths) async {
    if (uploadError != null) throw uploadError!;
    uploaded.add(id);
  }
}

String refOf(int n) => '$n'.padLeft(32, '0');

/// 第 [n] 筆草稿，識別碼與記下的時間都跟著 [n]。
OfflineDraft draftOf(
  int n, {
  Map<String, dynamic> payload = const {},
  OfflineDraftKind kind = OfflineDraftKind.transaction,
  OfflineDraftStatus status = OfflineDraftStatus.pending,
  int attempts = 0,
  String? error,
  String? posted,
  List<String> photos = const [],
}) {
  final at = DateTime(2026, 12, 24, 9, n);
  return OfflineDraft(
    clientRef: refOf(n),
    kind: kind,
    ledgerId: '',
    payload: kind == OfflineDraftKind.transfer
        ? {
            'fromAccountId': '薪轉戶',
            'toAccountId': '行動支付',
            'amount': 3000,
            'date': '2026-12-23',
            'note': '',
            ...payload,
          }
        : {
            'type': 'expense',
            'amount': 120,
            'currency': 'TWD',
            'date': '2026-12-24',
            'categoryId': '咖啡',
            'accountId': '行動支付',
            'note': '山上的咖啡店',
            'excludeFromStats': false,
            'tagIds': <String>[],
            ...payload,
          },
    status: status,
    createdAt: at,
    updatedAt: at,
    attempts: attempts,
    lastError: error,
    postedTransactionId: posted,
    photoPaths: photos,
  );
}

Future<void> putDrafts(List<OfflineDraft> drafts) async {
  await OfflineDraftStore.save('u', '', drafts);
  await OfflineDraftService.instance.refreshCount();
}

/// 沒有送成功、等著送、只差照片，各種都有。
List<OfflineDraft> mixedDrafts() => [
  draftOf(1, photos: ['a.enc', 'b.enc']),
  draftOf(
    2,
    payload: {'amount': 1280, 'note': '百貨公司週年慶買的外套和圍巾', 'categoryId': '衣服'},
    status: OfflineDraftStatus.failed,
    attempts: 1,
    error: '信用卡已停用，請選擇其他帳戶',
  ),
  draftOf(3, kind: OfflineDraftKind.transfer),
  draftOf(
    4,
    payload: {'note': '', 'amount': 85, 'categoryId': '捷運'},
    attempts: 1,
    error: '無法連線到後端（https://asset.shao.one）：SocketException',
  ),
  draftOf(
    5,
    payload: {'type': 'income', 'note': '年終獎金', 'amount': 52000},
    status: OfflineDraftStatus.failed,
    attempts: 5,
    error: '請求失敗（HTTP 503）',
  ),
  draftOf(
    6,
    payload: {'note': '聖誕大餐', 'amount': 2460, 'categoryId': '晚餐'},
    status: OfflineDraftStatus.failed,
    attempts: 1,
    posted: 'posted',
    error: '已入帳 · 另有 3 張照片待補上傳',
    photos: ['a.enc', 'b.enc', 'c.enc'],
  ),
];

/// 出國玩一趟、沒有網路時記的二十筆。
List<OfflineDraft> twentyDrafts() => [
  for (var n = 1; n <= 20; n++)
    draftOf(
      n,
      payload: {
        'amount': 80 + n * 37,
        'currency': n % 3 == 0 ? 'JPY' : 'TWD',
        'note': const ['便利商店', '拉麵', '地鐵', '伴手禮', ''][n % 5],
        'categoryId': const ['點心', '晚餐', '捷運', '日用品', '食材'][n % 5],
        'date': '2026-12-${10 + n ~/ 2}',
      },
    ),
];

void setUpDrafts() {
  tearDown(() {
    OfflineDraftService.overrideApi = null;
    OfflineDraftService.overrideSendContext = null;
  });
}
