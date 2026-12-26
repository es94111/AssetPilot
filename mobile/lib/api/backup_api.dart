import 'dart:io' show File;

import '../api_client.dart';

/// 一次還原或上傳在伺服器上的紀錄。
typedef BackupRecord = ({
  String action,
  String result,
  Map<String, dynamic> about,
});

/// 真的下載與上傳備份檔的地方。測試時換掉，不用準備很大的檔案。
Future<DownloadedFile> Function(
  String passphrase,
  void Function(int received) onProgress,
)
fetchBackup = _fetch;

Future<Object?> Function(
  File file,
  String name,
  String passphrase,
  void Function(int sent, int total) onProgress,
)
sendBackup = _send;

Future<DownloadedFile> _fetch(
  String passphrase,
  void Function(int received) onProgress,
) => ApiClient.instance.download(
  '/api/database/export',
  method: 'POST',
  body: {'passphrase': passphrase},
  fallbackName: 'assetpilot-postgres-backup.apb',
  onProgress: (received, _) => onProgress(received),
);

/// 伺服器收檔案最久 20 分鐘，還原最久 30 分鐘，失敗時還要換回原本的資料，
/// 所以等得比預設久。
Future<Object?> _send(
  File file,
  String name,
  String passphrase,
  void Function(int sent, int total) onProgress,
) => ApiClient.instance.upload(
  '/api/database/import',
  file,
  field: 'file',
  filename: name,
  fields: {'passphrase': passphrase},
  onProgress: onProgress,
  timeout: const Duration(minutes: 90),
);

/// 整站備份與還原、Restic、MEGA S4。只有管理員能用，寫入只有超級管理員可以。
/// 密語和金鑰只放在送出的內容裡，不寫進網址，所以不會留在紀錄。
extension BackupApi on ApiClient {
  static const restic = '/api/database/restic';
  static const mega = '/api/database/mega-s4';

  /// 整個網站加密成一個檔案。伺服器全部做好才開始送，不會先說有多大。
  Future<DownloadedFile> downloadSiteBackup(
    String passphrase, {
    required void Function(int received) onProgress,
  }) => fetchBackup(passphrase, onProgress);

  /// 用備份換掉整個網站。
  Future<Map<String, dynamic>> restoreSite(
    File file, {
    required String name,
    required String passphrase,
    required void Function(int sent, int total) onProgress,
  }) async => _answer(await sendBackup(file, name, passphrase, onProgress));

  Future<Map<String, dynamic>> resticStatus() => getMap(restic);

  Future<Map<String, dynamic>> saveResticSettings(
    Map<String, dynamic> settings,
  ) async => _answer(await request('PUT', restic, body: settings));

  /// 排進佇列就回答，由伺服器在背景做。
  Future<void> startResticBackup() async =>
      _answer(await request('POST', restic));

  Future<Map<String, dynamic>> megaStatus() => getMap(mega);

  Future<Map<String, dynamic>> saveMegaSettings(
    Map<String, String> settings,
  ) async => _answer(await request('PUT', mega, body: settings));

  /// 上傳完才會回答。
  Future<Map<String, dynamic>> uploadToMega(String passphrase) async => _answer(
    await request(
      'POST',
      mega,
      body: {'passphrase': passphrase},
      timeout: const Duration(minutes: 30),
    ),
  );

  /// 伺服器現在幾點。手機的時間可能不準，不能拿來找伺服器的紀錄。
  /// 管理員可以調伺服器的時間，但操作紀錄寫的是沒有調過的，所以要用 `realNow`。
  Future<DateTime> serverNow() async => DateTime.fromMillisecondsSinceEpoch(
    ((await adminServerTime())['realNow'] as num).toInt(),
    isUtc: true,
  );

  /// [userId] 從 [since] 以後最近一次做 [actions] 的紀錄，還沒有時是 null。
  Future<BackupRecord?> backupRecord(
    List<String> actions, {
    required String userId,
    required DateTime since,
  }) async {
    final query = Uri(
      queryParameters: {
        'action': actions.join(','),
        'user_id': userId,
        'start': since.toUtc().toIso8601String(),
        'pageSize': '1',
      },
    ).query;
    final page = await getMap('/api/admin/data-audit?$query');
    final row = (page['data'] as List).firstOrNull as Map?;
    if (row == null) return null;
    return (
      action: '${row['action']}',
      result: '${row['result']}',
      about: (row['metadata'] as Map? ?? const {}).cast<String, dynamic>(),
    );
  }

  /// 200 但內容不對（例如公共 Wi-Fi 的登入頁）不能當成做好了。
  static Map<String, dynamic> _answer(Object? reply) => reply is Map
      ? reply.cast<String, dynamic>()
      : throw const FormatException('不是伺服器的回應');
}
