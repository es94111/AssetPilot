// 後台的紀錄、金鑰與憑證共用的假伺服器。欄位與狀態碼照 server/internal 的
// adminusers、keyrotation 與 adminsystem，其他路徑交給設定頁的假伺服器。
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/platform/exchange_folder.dart';
import 'package:assetpilot/platform/file_exchange.dart';
import 'package:assetpilot/screens/settings/confirm_identity.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../steps.dart';

export '../admin_replies.dart' show adminLogin, adminUser;
export '../steps.dart';

int msAgo(Duration span) => settingsNow.subtract(span).millisecondsSinceEpoch;

Json auditLog(
  int i,
  String action, {
  String result = 'success',
  String user = 'u1',
  Json metadata = const {},
}) => {
  'id': 'log_$i',
  'user_id': user,
  'role': user.isEmpty ? 'system' : 'super_admin',
  'action': action,
  'ip_address': user.isEmpty ? '' : '203.0.113.5',
  'user_agent': user.isEmpty ? '' : 'Mozilla/5.0 (Macintosh)',
  'timestamp': settingsNow
      .subtract(Duration(minutes: 7 + i * 53))
      .toIso8601String(),
  'result': result,
  'is_admin_operation': 1,
  'metadata': metadata,
};

Json keySchedule(
  String purpose, {
  bool enabled = false,
  bool paused = false,
  int days = 365,
  String code = '',
}) => {
  'purpose': purpose,
  'enabled': enabled,
  'paused': paused,
  'intervalDays': days,
  'nextRunAt': enabled ? msAgo(const Duration(days: -40)) : 0,
  'lastCompletedAt': 0,
  'lastErrorCode': code,
  'lastErrorAt': code.isEmpty ? 0 : msAgo(const Duration(hours: 1)),
};

Json keyStatus({
  bool enabled = true,
  String error = '',
  int expected = 1,
  int online = 1,
  bool backup = false,
  List<Json>? schedules,
  List<Json> rotations = const [],
  List<Json> readiness = const [],
}) => {
  'keyringEnabled': enabled,
  'keyringErrorCode': error,
  'expectedInstanceCount': expected,
  'backupConfirmedAt': backup ? msAgo(const Duration(days: 2)) : 0,
  'freshInstanceCount': online,
  'instances': [
    for (var i = 0; i < online; i++)
      {
        'id': 'a1b2c3d$i',
        'lastSeenAt': msAgo(const Duration(seconds: 20)),
        'keyringEnabled': enabled,
        'online': true,
      },
  ],
  'schedules':
      schedules ??
      [
        keySchedule('api-token'),
        keySchedule('jwt', days: 90),
        keySchedule('photo'),
      ],
  'activeKeys': [
    for (final purpose in ['api-token', 'jwt'])
      {
        'kid': 'k_$purpose',
        'purpose': purpose,
        'status': 'active',
        'createdAt': msAgo(const Duration(days: 30)),
      },
  ],
  'rotations': rotations,
  'readiness': readiness,
};

Json rotation(
  String purpose,
  String status, {
  int scanned = 0,
  int done = 0,
  String code = '',
}) => {
  'id': 'rot_$purpose',
  'purpose': purpose,
  'status': status,
  'scanned': scanned,
  'reencrypted': done,
  'updatedAt': msAgo(const Duration(minutes: 3)),
  'lastErrorCode': code,
};

class SecurityServer {
  final settings = SettingsServer()..beAdmin();
  final files = FakeFileExchange();

  List<Json> logins = [];
  List<Json> audit = [];
  String retention = '90';
  Json keys = keyStatus();
  Json certs = {'originCert': null, 'originKeyExists': false, 'originCa': null};

  /// 這些步驟直接回指定的內容，例如 `POST /api/admin/certs/origin`。只發生一次。
  final refused = <String, (int, Json)>{};

  /// 做完了但回應不見，只發生一次。
  final lost = <String>{};

  /// 等這個完成才回應，用來測先送後到。
  final waits = <String, Future<void>>{};
  final requests = <http.Request>[];
  bool down = false;

  /// 匯出回的內容種類，公共 Wi-Fi 的登入頁是 text/html。
  String exportMime = 'text/csv; charset=utf-8';
  int identityAsked = 0;
  bool identity = true;

  List<Json> sent(String step) => [
    for (final r in requests)
      if ('${r.method} ${r.url.path}' == step) jsonDecode(r.body) as Json,
  ];
  Iterable<http.Request> get writes => requests.where((r) => r.method != 'GET');
  Iterable<http.Request> reads(String path) =>
      requests.where((r) => r.method == 'GET' && r.url.path == path);

  Future<void> install() async {
    await settings.install();
    final rest = ApiClient.testClientFactory!;
    ApiClient.testClientFactory = () => MockClient((request) async {
      final path = request.url.path;
      final step = '${request.method} $path';
      if (down) throw const SocketException('Failed host lookup');
      requests.add(request);
      for (final MapEntry(:key, :value) in waits.entries) {
        if ('${request.url}'.contains(key)) await value;
      }
      if (refused.remove(step) case (final status, final body)?) {
        return reply(body, status);
      }
      final answer = _answer(request, path);
      if (answer == null) {
        return http.Response.fromStream(
          await rest().send(
            http.Request(request.method, request.url)
              ..headers.addAll(request.headers)
              ..bodyBytes = request.bodyBytes,
          ),
        );
      }
      if (lost.remove(step)) throw const SocketException('lost');
      return answer;
    });
    FileExchange.instance = files;
    final ask = confirmIdentity;
    confirmIdentity = (_) async {
      identityAsked++;
      return identity;
    };
    final folder = Directory.systemTemp.createTempSync('ap-security');
    ExchangeFolder.forget();
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => folder.path);
    addTearDown(() {
      confirmIdentity = ask;
      ExchangeFolder.forget();
      messenger.setMockMethodCallHandler(channel, null);
      folder.deleteSync(recursive: true);
    });
  }

  http.Response? _answer(http.Request request, String path) {
    final method = request.method, query = request.url.queryParameters;
    final body = request.body.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(request.body) as Json;
    if (method != 'GET' && settings.user['isSuperAdmin'] != true) {
      return reply({'error': '一般管理員僅具讀取權限，無法執行此操作'}, 403);
    }
    switch ('$method $path') {
      case 'GET /api/admin/login-audit':
        return reply({
          'scope': query['scope'],
          'logs': query['scope'] == 'admin-self'
              ? [
                  for (final log in logins.take(2))
                    {...log}
                      ..remove('isSuccess')
                      ..remove('email'),
                ]
              : logins,
        });
      case 'POST /api/admin/login-audit/batch-delete':
        if (body['confirm'] != 'DELETE_LOGIN_AUDIT_LOGS') {
          return reply({'error': '需帶 confirm'}, 400);
        }
        return reply({'deleted': _drop(body['ids'] as List)});
      case 'GET /api/admin/data-audit':
        final rows = [
          for (final log in audit)
            if ((query['user_id'] ?? log['user_id']) == log['user_id'] &&
                (query['result'] ?? log['result']) == log['result'] &&
                (query['action'] ?? '${log['action']}')
                    .split(',')
                    .contains(log['action']))
              log,
        ];
        final size = int.parse(query['pageSize'] ?? '50');
        final page = int.parse(query['page'] ?? '1');
        return reply({
          'data': rows.skip((page - 1) * size).take(size).toList(),
          'total': rows.length,
          'page': page,
          'totalPages': rows.isEmpty ? 1 : (rows.length / size).ceil(),
        });
      case 'GET /api/admin/data-audit/export':
        return http.Response(
          'id,action\n',
          200,
          headers: {
            'content-type': exportMime,
            'content-disposition': 'attachment; filename="audit-log-1.csv"',
          },
        );
      case 'GET /api/admin/data-audit/retention':
        return reply({'retention_days': retention});
      case 'PUT /api/admin/data-audit/retention':
        retention = '${body['retention_days']}';
        return reply({'ok': true, 'retention_days': retention});
      case 'POST /api/admin/data-audit/purge':
        if (body['confirm'] != 'PURGE_EXPIRED_AUDIT_LOGS') {
          return reply({'error': '需帶 confirm'}, 400);
        }
        final before = audit.length;
        audit = audit.take(55).toList();
        return reply({
          'ok': true,
          'deleted': before - audit.length,
          'retention_days': retention,
          'cutoff': '2026-09-25T12:00:00.000Z',
        });
      case 'GET /api/admin/keyring-rotation':
        return reply(keys);
      case 'PUT /api/admin/keyring-rotation':
        keys = {
          ...keys,
          'expectedInstanceCount': body['expectedInstanceCount'],
          if (body['backupConfirmed'] == true)
            'backupConfirmedAt': settingsNow.millisecondsSinceEpoch,
          'schedules': [
            for (final row in (body['schedules'] as List).cast<Json>())
              keySchedule(
                '${row['purpose']}',
                enabled: row['enabled'] == true,
                days: row['intervalDays'] as int,
              ),
          ],
        };
        return reply({'success': true, 'status': keys});
      case 'POST /api/admin/keyring-rotation':
        keys = {
          ...keys,
          'schedules': [
            for (final row in (keys['schedules'] as List).cast<Json>())
              row['purpose'] == body['purpose']
                  ? {...row, 'paused': body['action'] == 'pause'}
                  : row,
          ],
        };
        return reply({'success': true, 'status': keys});
      case 'GET /api/admin/certs':
        return reply(certs);
      case 'POST /api/admin/certs/origin':
        certs = {
          ...certs,
          if (body.containsKey('cert')) 'originCert': cert(),
          if (body.containsKey('key')) 'originKeyExists': true,
        };
        return reply({'ok': true, 'requiresRestart': true});
      case 'POST /api/admin/certs/origin/ca':
        certs = {...certs, 'originCa': cert()};
        return reply({'ok': true, 'requiresRestart': true});
      case 'DELETE /api/admin/certs/origin/ca':
        certs = {...certs, 'originCa': null};
        return reply({'ok': true, 'requiresRestart': true});
      case 'DELETE /api/admin/certs/origin':
        final key = query['target'] == 'key';
        if (key && query['confirm'] != 'DELETE_ORIGIN_KEY') {
          return reply({'error': '需帶 confirm'}, 400);
        }
        certs = {...certs, key ? 'originKeyExists' : 'originCert': null};
        return reply({'ok': true, 'requiresRestart': true});
    }
    if (method == 'DELETE' && path.startsWith('/api/admin/login-audit/')) {
      final deleted = _drop([Uri.decodeComponent(path.split('/').last)]);
      return deleted == 0
          ? reply({'error': '登入紀錄不存在'}, 404)
          : reply({'deleted': deleted});
    }
    return null;
  }

  int _drop(List<Object?> ids) {
    final before = logins.length;
    logins = [
      for (final log in logins)
        if (!ids.contains(log['id'])) log,
    ];
    return before - logins.length;
  }
}

Json cert({String to = 'Mar 25 00:00:00 2028 GMT'}) => {
  'subject': 'CN=example.com',
  'validFrom': 'Mar 25 00:00:00 2026 GMT',
  'validTo': to,
};
