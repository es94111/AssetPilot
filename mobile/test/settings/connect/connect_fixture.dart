// AI 工具、API 權杖與 Webhook 測試共用的假伺服器。欄位、狀態碼與說法照 server/internal 的
// apitoken、webhooks、mcpauth。這裡的權杖都是假的。
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/screens/settings/connect/connect_words.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../settings_rows.dart' show Json;

/// 台北 2026-12-24 20:00。
final now = DateTime.utc(2026, 12, 24, 12);

String at(Duration fromNow) => now.add(fromNow).toIso8601String();

Json tokenRow(
  String id,
  String name, {
  List<String> scopes = const ['transactions:read'],
  String status = 'active',
  String? used,
  String? expires,
}) => {
  'id': id,
  'name': name,
  'status': status,
  'scopes': scopes,
  'prefix': 'ap_api_Zx81kQ0',
  'createdAt': at(const Duration(days: -40)),
  'lastUsedAt': used,
  'expiresAt': expires,
};

Json hookRow(
  String id,
  String url, {
  List<String> events = const [
    'transaction.created',
    'transaction.updated',
    'transaction.deleted',
  ],
  bool active = true,
  String? good,
  String? bad,
}) => {
  'id': id,
  'url': url,
  'events': events,
  'active': active,
  'secretPrefix': 'whsec_AAAAAAAA',
  'createdAt': at(const Duration(days: -30)),
  'updatedAt': at(const Duration(days: -30)),
  'lastSuccessAt': good,
  'lastFailureAt': bad,
};

Json deliveryRow(
  String id, {
  String event = 'transaction.created',
  String status = 'success',
  int attempts = 1,
  int? code = 200,
  String error = '',
  Duration ago = const Duration(hours: 1),
}) => {
  'id': id,
  'subscriptionId': 'h1',
  'eventType': event,
  'status': status,
  'attempts': attempts,
  'lastStatusCode': code,
  'lastError': error,
  'createdAt': at(-ago),
  'updatedAt': at(-ago),
  'deliveredAt': status == 'success' ? at(-ago) : null,
};

Json connectionRow(
  String id,
  String name, {
  bool create = false,
  bool note = false,
  List<String>? tools,
  String? expires,
  Duration used = const Duration(hours: 3),
}) => {
  'readTools': ?tools,
  'expiresAt': ?expires,
  'clientId': id,
  'clientName': name,
  'allowCreate': create,
  'allowUpdateNote': note,
  'firstConnectedAt': at(const Duration(days: -20)),
  'lastUsedAt': at(-used),
};

Json credentialRow(
  String id,
  String name, {
  String status = 'active',
  String? used,
  String? expires,
  List<String>? tools,
}) => {
  'readTools': ?tools,
  'id': id,
  'name': name,
  'status': status,
  'allowCreate': false,
  'allowUpdateNote': false,
  'createdAt': at(const Duration(days: -5)),
  'lastUsedAt': used,
  'expiresAt': expires,
};

class ConnectServer {
  List<Json> tokens = [
    tokenRow(
      't1',
      '家裡的自動化',
      scopes: const ['transactions:read', 'transactions:write', 'rates:read'],
      used: at(const Duration(hours: -2)),
      expires: at(const Duration(days: 60)),
    ),
    tokenRow('t2', '備份程式', expires: at(const Duration(days: 5, hours: 2))),
    tokenRow('t3', '舊手機', status: 'revoked'),
    tokenRow(
      't4',
      '去年的',
      status: 'expired',
      expires: at(const Duration(days: -30)),
    ),
  ];
  List<Json> hooks = [
    hookRow(
      'h1',
      'https://hooks.example.com/assetpilot/',
      good: at(const Duration(days: -2)),
      bad: at(const Duration(hours: -1)),
    ),
    hookRow(
      'h2',
      'https://n8n.example.org/webhook/7f3',
      events: const ['transaction.created'],
      active: false,
      good: at(const Duration(hours: -5)),
    ),
  ];
  List<Json> deliveries = [
    deliveryRow(
      'd1',
      status: 'pending',
      attempts: 2,
      code: 503,
      error: 'HTTP 503',
    ),
    deliveryRow(
      'd2',
      event: 'transaction.deleted',
      status: 'failed',
      attempts: 5,
      code: null,
      error: 'x509: certificate has expired',
      ago: const Duration(days: 1),
    ),
    deliveryRow('d3', ago: const Duration(days: 2)),
    deliveryRow('d4', status: 'pending', attempts: 0, code: null),
  ];
  List<Json> connections = [
    connectionRow('https://chatgpt.com/oauth/a.json', 'ChatGPT', create: true),
  ];
  List<Json> credentials = [
    credentialRow(
      'c1',
      '桌機的 Cursor',
      used: at(const Duration(minutes: -30)),
      expires: at(const Duration(days: 80)),
      tools: const ['list_transactions', 'list_accounts'],
    ),
    credentialRow('c2', '舊筆電', status: 'revoked'),
  ];

  bool down = false;

  /// 這些路徑回 500。
  final broken = <String>{};

  /// 做完了但回應不見。只發生一次。
  final lost = <String>{};

  /// 直接回這個狀態。只發生一次。
  final refused = <String, (int, Object)>{};
  final requests = <http.Request>[];
  int _made = 0;

  List<Json> sent(String step) => [
    for (final r in requests)
      if ('${r.method} ${r.url.path}' == step && r.body.isNotEmpty)
        jsonDecode(r.body) as Json,
  ];
  List<String> get writes => [
    for (final r in requests)
      if (r.method != 'GET') '${r.method} ${r.url.path}',
  ];

  Future<void> install() async {
    SharedPreferences.setMockInitialValues({'authCookie': 'authToken=test'});
    FlutterSecureStorage.setMockInitialValues({});
    ApiClient.testClientFactory = () => MockClient(_handle);
    ConnectivityService.instance.isOnline.value = true;
    LedgerClock.reset();
    LedgerClock.overrideUtcNow = () => now;
    await LedgerClock.learn({'today': '2026-12-24', 'hour': 20});
    connectNow = () => now;
    addTearDown(() {
      ApiClient.testClientFactory = null;
      ConnectivityService.instance.isOnline.value = true;
      LedgerClock.overrideUtcNow = null;
      LedgerClock.reset();
      connectNow = DateTime.now;
    });
  }

  static http.Response _reply(Object body, [int status = 200]) => http.Response(
    body is String ? body : jsonEncode(body),
    status,
    headers: {
      'content-type': body is String
          ? 'text/html; charset=utf-8'
          : 'application/json; charset=utf-8',
    },
  );

  Future<http.Response> _handle(http.Request request) async {
    if (down) throw const SocketException('Failed host lookup');
    requests.add(request);
    final path = request.url.path, step = '${request.method} $path';
    if (broken.contains(path)) return _reply({'error': '內部錯誤'}, 500);
    if (refused.remove(step) case (final status, final body)?) {
      return _reply(body, status);
    }
    final result = _answer(request);
    if (lost.remove(step)) throw const SocketException('lost');
    return result;
  }

  http.Response _answer(http.Request request) {
    final body = request.body.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(request.body) as Json;
    final [_, _, _, kind, ...rest] = request.url.path.split('/');
    final id = rest.isEmpty ? '' : Uri.decodeComponent(rest.last);
    return switch (kind) {
      'api-tokens' => _tokens(request.method, id, body),
      'webhooks' => _hooks(request.method, id, body),
      'mcp-credentials' => _credentials(request.method, id, body),
      'mcp-oauth-connections' => _connections(request.method, id, body),
      _ => _reply(const {'success': true}),
    };
  }

  static bool _change(List<Json> rows, String key, String id, Json patch) {
    final row = rows.where((row) => row[key] == id).firstOrNull;
    row?.addAll(patch);
    return row != null;
  }

  http.Response _tokens(String method, String id, Json body) {
    switch (method) {
      case 'GET':
        return _reply({'tokens': tokens.isEmpty ? null : tokens});
      case 'POST':
        final row = tokenRow(
          'n${++_made}',
          '${body['name']}',
          scopes: [for (final s in body['scopes'] as List) '$s'],
          expires: body['expiresAt'] as String?,
        );
        tokens = [row, ...tokens];
        return _reply({'token': row, 'secret': 'fake-token-$_made'}, 201);
      case 'PATCH' when _change(tokens, 'id', id, body):
        return _reply({'token': tokens.firstWhere((t) => t['id'] == id)});
      case 'DELETE' when _change(tokens, 'id', id, {'status': 'revoked'}):
        return _reply({'success': true, 'token': const {}});
    }
    return _reply({'error': '找不到此 API Token'}, 404);
  }

  http.Response _hooks(String method, String id, Json body) {
    if (id == 'deliveries') return _reply({'deliveries': deliveries});
    switch (method) {
      case 'GET':
        return _reply({'subscriptions': hooks});
      case 'POST':
        var url = '${body['url']}';
        if (Uri.parse(url).path.isEmpty) url = '$url/';
        final row = hookRow(
          'n${++_made}',
          url,
          events: [for (final e in body['events'] as List) '$e'],
        );
        hooks = [row, ...hooks];
        return _reply({'subscription': row, 'secret': 'fake-hook-$_made'}, 201);
      case 'PATCH' when _change(hooks, 'id', id, body):
        return _reply({'subscription': hooks.firstWhere((h) => h['id'] == id)});
      case 'DELETE' when hooks.any((h) => h['id'] == id):
        hooks = [...hooks]..removeWhere((h) => h['id'] == id);
        return _reply({'success': true});
    }
    return _reply({'error': '找不到此 Webhook 訂閱'}, 404);
  }

  http.Response _credentials(String method, String id, Json body) {
    switch (method) {
      case 'GET':
        return _reply({'credentials': credentials});
      case 'POST':
        final row = credentialRow(
          'n${++_made}',
          '${body['name']}',
          expires: body['expiresAt'] as String?,
        );
        credentials = [row, ...credentials];
        return _reply({'credential': row, 'token': 'fake-mcp-$_made'}, 201);
      case 'PATCH' when _change(credentials, 'id', id, body):
        return _reply({
          'credential': credentials.firstWhere((c) => c['id'] == id),
        });
      case 'DELETE' when _change(credentials, 'id', id, {'status': 'revoked'}):
        return _reply({'success': true});
    }
    return _reply({'error': '找不到此憑證'}, 404);
  }

  http.Response _connections(String method, String id, Json body) {
    switch (method) {
      case 'GET':
        return _reply({'connections': connections});
      case 'PATCH' when _change(connections, 'clientId', id, body):
        return _reply({
          'connection': connections.firstWhere((c) => c['clientId'] == id),
        });
      case 'DELETE' when connections.any((c) => c['clientId'] == id):
        connections = [...connections]..removeWhere((c) => c['clientId'] == id);
        return _reply({'ok': true});
    }
    return _reply({'error': '找不到此連線'}, 404);
  }
}

/// 剪貼簿的替身。[works] 是 false 時複製會失敗。
class FakeClipboard {
  FakeClipboard(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        if (!works) throw PlatformException(code: 'denied');
        text = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
  }

  bool works = true;
  String? text;
}
