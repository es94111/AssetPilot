// 備份頁面測試共用的假伺服器。欄位、狀態碼與說法照 server/internal/backup，
// 稽核紀錄的樣子是連真的伺服器還原時抄下來的。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/api/backup_api.dart';
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/platform/file_exchange.dart';
import 'package:assetpilot/screens/settings/confirm_identity.dart';
import 'package:assetpilot/screens/transfer/backup/backup_watch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../settings/settings_fixture.dart';

export '../settings/settings_fixture.dart' show Json, SettingsServer, ago;

const goodPhrase = 'correct horse battery 1';
const snapshotPath = 'backups/before-restore-20261224120000-aa.apb';

final now = settingsNow.toUtc();

Json auditRecord(
  String action,
  String result,
  Json about, [
  Duration later = const Duration(seconds: 5),
]) => {
  'id': 'a',
  'user_id': 'u1',
  'role': 'super_admin',
  'action': action,
  'timestamp': now.add(later).toIso8601String(),
  'result': result,
  'metadata': about,
};

Json resticReply({
  bool configured = true,
  Json settings = const {},
  Json? last,
  Json? good,
  bool? sealed,
}) => {
  'configured': configured,
  'settings': <String, dynamic>{
    'enabled': true,
    'intervalHours': 6,
    'retentionDays': 14,
    'minimumSnapshots': 8,
    ...settings,
  },
  'nextRunAt': DateTime.utc(2026, 12, 24, 16).millisecondsSinceEpoch,
  'lastRun': last,
  'lastSuccess': good,
  'secretsSealed': ?sealed,
};

Json resticRun(String id, String status, [Json more = const {}]) => {
  'id': id,
  'source': 'manual',
  'status': status,
  'requestedAt': DateTime.utc(2026, 12, 24, 10).millisecondsSinceEpoch,
  'startedAt': null,
  'finishedAt': DateTime.utc(2026, 12, 24, 10, 5).millisecondsSinceEpoch,
  'snapshotId': null,
  'knownGaps': 0,
  'errorCode': null,
  'maintenanceError': false,
  ...more,
};

class BackupServer {
  final site = SettingsServer()..beAdmin();
  final files = FakeFileExchange();

  Json restic = resticReply();
  Json mega = {
    'configured': true,
    'missing': <String>[],
    'endpoint': 'https://s3.eu-central-1.s4.mega.io',
    'region': 'eu-central-1',
    'bucket': 'my-backup',
    'prefix': 'assetpilot',
  };

  /// 操作紀錄，新的在前面。
  List<Json> audit = [];

  /// 還原中，需要登入的都回 503。
  bool paused = false;
  bool signedOut = false;

  /// 管理員把伺服器時間往後調了多少。操作紀錄不跟著調。
  Duration shifted = Duration.zero;

  /// 身分確認的結果，用完以後都通過。
  final identity = <bool>[];
  int asked = 0;

  /// 換掉某一支的回應，例如 `PUT /api/database/restic`。只用一次。
  final next = <String, FutureOr<http.Response> Function(http.Request)>{};
  final requests = <http.Request>[];

  /// 送出的還原：檔名與密語。
  final restores = <(String, String)>[];
  final downloads = <String>[];
  Future<Object?> Function(void Function(int, int) progress)? onRestore;
  Future<List<int>> Function(void Function(int) progress)? onDownload;

  Iterable<http.Request> to(String step) =>
      requests.where((r) => '${r.method} ${r.url.path}' == step);
  Json sent(String step) => jsonDecode(to(step).last.body) as Json;

  Future<void> install() async {
    await site.install();
    ApiClient.testClientFactory = () => MockClient(_handle);
    // 讀出登入，之後才看得出有沒有登出。
    await ApiClient.instance.init();
    BackupWatch.restore.reset();
    BackupWatch.cloud.reset();
    FileExchange.instance = files;
    final (oldFetch, oldSend, oldAsk) = (
      fetchBackup,
      sendBackup,
      confirmIdentity,
    );
    confirmIdentity = (_) async {
      asked++;
      return identity.isEmpty || identity.removeAt(0);
    };
    fetchBackup = (phrase, progress) async {
      downloads.add(phrase);
      final bytes = await onDownload?.call(progress) ?? apb();
      return (
        file: tempFile('download', bytes),
        name: 'assetpilot-postgres-backup-1.apb',
        mime: 'application/octet-stream',
      );
    };
    sendBackup = (file, name, phrase, progress) async {
      restores.add((name, phrase));
      return onRestore == null ? restored : await onRestore!(progress);
    };
    addTearDown(() {
      fetchBackup = oldFetch;
      sendBackup = oldSend;
      confirmIdentity = oldAsk;
      BackupWatch.clock = DateTime.now;
    });
  }

  static const restored = {
    'ok': true,
    'message': 'PostgreSQL 資料庫還原成功，請重新登入。',
    'beforeRestorePath': snapshotPath,
  };

  /// 使用者挑了這個檔案。
  void picks(String name, List<int> bytes, {int? size}) =>
      files.next = PickedFile(
        file: tempFile(name, bytes),
        name: name,
        size: size ?? bytes.length,
      );

  static List<int> apb([int size = 500]) => [
    ...'APB1'.codeUnits,
    ...List.filled(size, 7),
  ];

  static File tempFile(String name, List<int> bytes) {
    final folder = Directory.systemTemp.createTempSync('backup_test');
    addTearDown(() {
      if (folder.existsSync()) folder.deleteSync(recursive: true);
    });
    return File('${folder.path}/$name')..writeAsBytesSync(bytes);
  }

  Future<http.Response> _handle(http.Request request) async {
    final step = '${request.method} ${request.url.path}';
    requests.add(request);
    if (site.down) throw const SocketException('Failed host lookup');
    if (signedOut) return reply({'error': '請先登入'}, 401);
    if (paused) {
      return reply({
        'error': '資料庫暫時無法使用，請稍後再試',
        'code': 'DATABASE_UNAVAILABLE',
      }, 503);
    }
    if (next.remove(step) case final answer?) return answer(request);
    final query = request.url.queryParameters;
    switch (step) {
      case 'GET /api/auth/me':
        return reply({'user': site.user});
      case 'GET /api/admin/server-time':
        return reply({
          'realNow': now.millisecondsSinceEpoch,
          'effectiveNow': now.add(shifted).millisecondsSinceEpoch,
          'offsetMs': shifted.inMilliseconds,
        });
      case 'GET /api/admin/data-audit':
        final actions = '${query['action']}'.split(',');
        final rows = [
          for (final row in audit)
            if (actions.contains(row['action']) &&
                (query['user_id'] ?? row['user_id']) == row['user_id'] &&
                (query['result'] ?? row['result']) == row['result'] &&
                '${row['timestamp']}'.compareTo(query['start'] ?? '') >= 0)
              row,
        ];
        return reply({'data': rows.take(1).toList(), 'total': rows.length});
      case 'GET /api/database/restic':
        return reply(restic);
      case 'PUT /api/database/restic':
        restic = {...restic, 'settings': jsonDecode(request.body)};
        return reply(restic);
      case 'POST /api/database/restic':
        restic = {...restic, 'lastRun': resticRun('new', 'queued')};
        return reply({'id': 'new', 'status': 'queued'}, 202);
      case 'GET /api/database/mega-s4':
        return reply(mega);
      case 'PUT /api/database/mega-s4':
        final body = jsonDecode(request.body) as Json
          ..remove('accessKeyId')
          ..remove('secretAccessKey');
        mega = {...mega, ...body};
        return reply(mega);
      case 'POST /api/database/mega-s4':
        return reply({
          'ok': true,
          'filename': 'b.apb',
          'bucket': 'my-backup',
          'key': 'assetpilot/b.apb',
        });
      case 'POST /api/auth/logout':
        return okReply;
    }
    return notFound;
  }
}
