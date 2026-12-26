// 設定類頁面測試共用的假伺服器。欄位、狀態碼與說法照 asset_openapi.yaml 和
// server/internal 的 account、login、ledger、categories、adminusers、adminsystem。
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/offline/offline_draft_store.dart';
import 'package:assetpilot/screens/admin/admin_parts.dart' show AdminJob;
import 'package:assetpilot/screens/settings/settings_feed.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'admin_answers.dart';
import 'admin_replies.dart';
import 'category_answers.dart';
import 'settings_rows.dart';

export 'settings_rows.dart';

/// 格式和伺服器產生的相同，不是真的復原碼。
final recoveryCodes = [
  for (var i = 0; i < 10; i++) 'TST$i-WXYZ-0123-4567-89AB-CDEF-GHJK-MNP$i',
];

class SettingsServer {
  Json user = {
    'id': 'u1',
    'email': 'demo@example.com',
    'displayName': '小明',
    'isAdmin': false,
    'adminRole': '',
    'isSuperAdmin': false,
    'themeMode': 'system',
    'hasPassword': false,
    'googleLinked': true,
    'appleLinked': false,
    'avatarUrl': '',
    'defaultCurrency': 'TWD',
  };
  String timezone = 'Asia/Taipei';
  List<String> pinned = ['TWD', 'USD'];
  bool smartAssist = true;
  bool googleOpen = true;
  List<Json> passkeys = [
    {'id': 'k1', 'deviceName': 'iPhone', 'createdAt': '2026-11-14'},
    {'id': 'k2', 'deviceName': 'Windows', 'createdAt': '2026-12-21'},
  ];
  Json codes = {
    'generated': true,
    'remaining': 9,
    'total': 10,
    'createdAt': DateTime.utc(2026, 11, 25).millisecondsSinceEpoch,
  };
  List<Json> sessions = [
    session('s2', 'macOS · Safari', const Duration(days: 3), ip: '203.0.113.5'),
    session(
      's1',
      'AssetPilot App（iOS）',
      const Duration(hours: 2),
      current: true,
    ),
    session('s3', 'Windows · Chrome', const Duration(days: 1)),
  ];
  List<Json> logins = [
    for (var i = 0; i < 14; i++)
      {
        'loginAt': ago(Duration(hours: 2 + i * 30)),
        'ipAddress': '203.0.113.${i % 4 + 3}',
        'country': i % 5 == 4 ? 'JP' : 'TW',
        'loginMethod': i.isEven ? 'passkey' : 'google',
        'device': i.isEven ? 'AssetPilot App（iOS）' : 'Windows · Chrome',
        'deviceId': 'a81fbb20',
        'isAdminLogin': i == 3,
      },
  ];
  List<Json> schedules = [
    {'id': 'rs_1', 'enabled': true},
    {'id': 'rs_2', 'enabled': false},
  ];

  /// 手機通知：網站有沒有開放、登記了哪一支手機、要通知哪些。
  Json pushSite = {
    'android': true,
    'ios': true,
    'firebase': {
      'projectId': 'demo',
      'appId': '1:1:android:a',
      'apiKey': 'key',
      'senderId': '1',
    },
  };
  Json? pushPhone;
  Json pushKinds = {
    'bill_due': true,
    'budget_exceeded': true,
    'dividend': false,
  };

  List<Json> ledgers = [
    ledgerRow(personalLedger, 'Personal'),
    ledgerRow('home', '我們家', members: 3),
    ledgerRow('club', '登山社', role: 'viewer', members: 12),
  ];
  late final members = <String, List<Json>>{
    'home': [
      memberRow('u1', 'demo@example.com', '小明', 'owner'),
      memberRow('u2', 'mei@example.com', '小美', 'editor'),
      memberRow('u3', 'grandpa@example.com', null, 'viewer'),
    ],
    'club': [
      memberRow('u9', 'leader@example.com', '阿山', 'owner'),
      memberRow('u1', 'demo@example.com', '小明', 'viewer'),
    ],
  };
  List<Json> invitations = [
    {
      'id': 'i1',
      'email': 'auntie@example.com',
      'role': 'viewer',
      'createdAt': ago(const Duration(days: 1)),
      'expiresAt': ago(const Duration(days: -6)),
    },
  ];
  List<Json> audit = [
    auditRow('a1', 'POST /api/transactions', 'transactions'),
    auditRow(
      'a2',
      'member.role_changed',
      'members',
      target: 'u3',
      metadata: {'role': 'viewer'},
    ),
    auditRow('a3', 'DELETE /api/budgets', 'budgets', result: 'denied_viewer'),
    auditRow('a4', 'MCP create_transaction', 'transactions'),
    auditRow('a5', 'recurring.generated', 'recurring'),
    auditRow('a6', 'ledger.created', 'ledgers'),
  ];

  List<Json> categories = demoCategories();

  /// 每個分類用到它的交易（父分類包含子分類）。
  late final transactions = <Json>[
    for (var i = 0; i < 3; i++)
      {
        'id': 't$i',
        'categoryId': 'taxi',
        'isFxFee': false,
        'updatedAt': 500 + i,
      },
  ];
  List<Json> rules = [];
  List<Json> goals = [];

  late Json admin = adminReplies();

  /// 舊的伺服器：沒有改名與刪除，也不認得 `usage=1`。
  bool old = false;

  /// 登入超過五分鐘了，要重新確認身分。
  bool staleLogin = false;
  bool down = false;

  /// 這些路徑回 500。
  final broken = <String>{};

  /// 做完了但回應不見，例如 `PATCH /api/ledgers/home`。只發生一次。
  final lost = <String>{};

  /// 直接回這個狀態，例如 `PUT /api/categories/food`。只發生一次。
  final refused = <String, (int, Json)>{};
  final requests = <http.Request>[];

  Iterable<http.Request> to(String step) =>
      requests.where((r) => '${r.method} ${r.url.path}' == step);
  List<Json> sent(String step) => [
    for (final r in to(step)) jsonDecode(r.body) as Json,
  ];
  Iterable<http.Request> get writes => requests.where((r) => r.method != 'GET');

  Future<void> install() async {
    SharedPreferences.setMockInitialValues({'authCookie': 'authToken=test'});
    FlutterSecureStorage.setMockInitialValues({});
    OfflineDraftStore.overrideBackend = <String, String>{};
    ApiClient.testClientFactory = () => MockClient(_handle);
    ConnectivityService.instance.isOnline.value = true;
    LedgerClock.reset();
    LedgerClock.overrideUtcNow = () => settingsNow;
    LedgerClock.tick();
    Feed.clock = () => settingsNow;
    // 帳本時區是台北，和測試的電腦在哪個時區無關。
    await LedgerClock.learn({'today': '2026-12-24', 'hour': 20});
    for (final job in [AdminJob.stocks, AdminJob.encrypt, AdminJob.compress]) {
      job.reset();
    }
    addTearDown(() async {
      ApiClient.testClientFactory = null;
      OfflineDraftStore.overrideBackend = null;
      Feed.clock = DateTime.now;
      LedgerClock.overrideUtcNow = null;
      LedgerClock.reset();
      await ApiClient.instance.setActiveLedgerId('');
    });
  }

  void beAdmin({bool superAdmin = true}) => user = {
    ...user,
    'isAdmin': true,
    'adminRole': superAdmin ? 'super' : 'readonly',
    'isSuperAdmin': superAdmin,
  };

  Future<http.Response> _handle(http.Request request) async {
    final path = request.url.path;
    final step = '${request.method} $path';
    if (down) throw const SocketException('Failed host lookup');
    requests.add(request);
    if (broken.contains(path)) return reply({'error': '內部錯誤'}, 500);
    if (refused.remove(step) case (final status, final body)?) {
      return reply(body, status);
    }
    final result = _answer(request, path, step);
    if (lost.remove(step)) throw const SocketException('lost');
    return result;
  }

  http.Response get _reauth =>
      reply({'error': '為了安全，請重新登入，並在五分鐘內再操作一次', 'reauthRequired': true}, 403);

  http.Response _answer(http.Request request, String path, String step) {
    final body = request.body.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(request.body) as Json;
    final query = request.url.queryParameters;
    if (path.startsWith('/api/ledgers')) return _ledger(request, path, body);
    if (path.startsWith('/api/categories')) {
      return answerCategory(request, path, body);
    }
    if (path.startsWith('/api/admin/')) return answerAdmin(request, path, body);
    if (path == '/api/account/passkey/challenge') {
      return reply({
        'key': 'k',
        'challenge': 'c',
        'reauth': staleLogin ? 'passkey' : 'none',
      });
    }
    if (path.startsWith('/api/account/passkey/')) {
      final id = path.split('/').last;
      if (!passkeys.any((k) => k['id'] == id)) {
        return reply({'error': '找不到此 Passkey'}, 404);
      }
      passkeys = [
        for (final key in passkeys)
          if (key['id'] != id)
            key
          else if (request.method == 'PUT')
            {...key, 'deviceName': body['deviceName']},
      ];
      return reply({'success': true});
    }
    if (path.startsWith('/api/account/sessions/')) {
      final id = path.split('/').last;
      sessions = [...sessions]..removeWhere((s) => s['id'] == id);
      return reply({'ok': true, 'current': false});
    }
    switch (step) {
      case 'GET /api/auth/me':
        return reply({'user': user});
      case 'POST /api/auth/logout':
        return okReply;
      case 'GET /api/auth/google/state':
        return reply({'state': 's', 'bindingToken': 'b', 'reauth': 'none'});
      case 'GET /api/config':
        return reply({
          'googleClientId': googleOpen ? 'client.apps' : null,
          'googleCodeFlow': googleOpen,
          'appleClientId': null,
          'appleEnabled': false,
        });
      case 'GET /api/account/passkeys':
        return reply({'passkeys': passkeys});
      case 'GET /api/account/recovery-codes':
        return reply(codes);
      case 'POST /api/account/recovery-codes':
        if (staleLogin) return _reauth;
        codes = {...codes, 'generated': true, 'remaining': 10, 'total': 10};
        return reply({...codes, 'codes': recoveryCodes});
      case 'GET /api/account/sessions':
        return reply({'sessions': sessions});
      case 'GET /api/user/login-audit':
        return reply({'logs': logins});
      case 'DELETE /api/account/settings/google':
        user = {...user, 'googleLinked': false};
        return okReply;
      case 'DELETE /api/account/settings/delete':
        if (staleLogin) return _reauth;
        if ('${body['confirmEmail']}'.toLowerCase() != user['email']) {
          return reply({'error': '請輸入正確的帳號電子信箱以確認刪除'}, 400);
        }
        return reply({'success': true});
      case 'PUT /api/account/settings/display-name':
        user = {...user, 'displayName': body['displayName']};
        return okReply;
      case 'GET /api/users/me':
        return reply({
          'id': 'u1',
          'email': user['email'],
          'display_name': user['displayName'],
          'timezone': timezone,
        });
      case 'PATCH /api/users/me/timezone':
        timezone = '${body['timezone']}';
        return reply({'id': 'u1', 'timezone': timezone});
      case 'PUT /api/user/settings/default-currency':
        user = {...user, 'defaultCurrency': body['defaultCurrency']};
        return reply({'defaultCurrency': body['defaultCurrency']});
      case 'GET /api/user/settings/pinned-currencies':
        return reply({'pinnedCurrencies': pinned});
      case 'PUT /api/user/settings/pinned-currencies':
        pinned = [for (final c in body['pinnedCurrencies'] as List) '$c'];
        return reply({'pinnedCurrencies': pinned});
      case 'GET /api/user/settings/smart-assist':
        return reply({'enabled': smartAssist});
      case 'PUT /api/user/settings/smart-assist':
        smartAssist = body['enabled'] == true;
        return reply({'enabled': smartAssist});
      case 'GET /api/push/device':
        return reply({...pushSite, 'registered': pushPhone != null});
      case 'PUT /api/push/device':
        pushPhone = body;
        return okReply;
      case 'DELETE /api/push/device':
        final removed = pushPhone == null ? 0 : 1;
        pushPhone = null;
        return reply({'ok': true, 'removed': removed});
      case 'POST /api/push/device/test':
        return pushPhone == null
            ? reply({'error': '這支手機還沒有打開通知', 'code': 'NoSubscription'}, 409)
            : okReply;
      case 'GET /api/push/preferences':
        return reply({'preferences': pushKinds});
      case 'PUT /api/push/preferences':
        pushKinds = {...pushKinds, ...body};
        return reply({'ok': true, 'preferences': pushKinds});
      case 'GET /api/user/report-schedules':
        return reply(schedules);
      case 'GET /api/home':
        return reply({'today': '2026-12-24', 'hour': 20});
      case 'GET /api/recurring':
        return reply(rules);
      case 'GET /api/budgets':
        return reply(const <Object>[]);
      case 'GET /api/goals':
        return reply(goals);
      case 'GET /api/transactions':
        final id = query['categoryId'];
        final ids = {
          id,
          for (final c in categories)
            if (c['parentId'] == id) c['id'],
        };
        final rows = [
          for (final t in transactions)
            if (id == null || ids.contains(t['categoryId'])) t,
        ];
        final limit = int.parse(query['limit'] ?? '100');
        return reply({
          'data': rows.take(limit).toList(),
          'total': rows.length,
          'page': 1,
          'totalPages': 1,
        });
      case 'POST /api/transactions/batch-update':
        final fields = (body['patch'] ?? body['fields']) as Json;
        for (final t in transactions) {
          if ((body['ids'] as List).contains(t['id'])) {
            t['categoryId'] = fields['categoryId'];
          }
        }
        return reply({'updated': (body['ids'] as List).length});
      case 'GET /api/push/public-key':
        return reply(admin['push']);
      case 'GET /api/database/mega-s4':
        return reply(admin['mega']);
      case 'GET /api/database/restic':
        return user['isSuperAdmin'] == true
            ? reply(admin['restic'])
            : reply({'error': '一般管理員僅具讀取權限，無法執行此操作'}, 403);
      case 'GET /api/transactions/attachments/storage':
        return reply(admin['photos']);
    }
    return notFound;
  }

  http.Response _ledger(http.Request request, String path, Json body) {
    final method = request.method;
    if (path == '/api/ledgers') {
      if (method == 'GET') return reply(ledgers);
      final row = ledgerRow('new${ledgers.length}', '${body['name']}');
      ledgers = [...ledgers, row];
      return reply({
        'id': row['id'],
        'name': row['name'],
        'isShared': true,
        'role': 'owner',
        'memberCount': 1,
      }, 201);
    }
    if (path == '/api/ledgers/invitations/accept') {
      ledgers = [...ledgers, ledgerRow('joined', '朋友旅遊', role: 'editor')];
      return reply({'ledgerId': 'joined', 'role': 'editor', 'accepted': true});
    }
    final parts = path.split('/');
    final id = Uri.decodeComponent(parts[3]);
    final at = ledgers.indexWhere((row) => row['id'] == id);
    if (at < 0) return reply({'error': '找不到帳本或沒有存取權'}, 404);
    final owner = ledgers[at]['role'] == 'owner';
    if (parts.length == 4) {
      if (old) return notFound;
      if (!owner) return reply({'error': '沒有管理此帳本的權限'}, 403);
      if (method == 'PATCH') {
        ledgers = [...ledgers]..[at] = {...ledgers[at], 'name': body['name']};
        return reply({'id': id, 'name': body['name']});
      }
      if (staleLogin) return _reauth;
      if ((members[id]?.length ?? 1) > 1) {
        return reply({
          'error': '這本帳本還有其他成員，請先移除成員，或把帳本移交給別人',
          'code': 'ledger_has_members',
        }, 409);
      }
      if (body['confirmName'] != ledgers[at]['name']) {
        return reply({'error': '帳本名稱不符'}, 400);
      }
      ledgers = [...ledgers]..removeAt(at);
      return reply({'success': true});
    }
    final people =
        members[id] ?? [memberRow('u1', '${user['email']}', '小明', 'owner')];
    switch ('$method ${parts[4]}') {
      case 'GET members':
        return reply({'ledger': ledgers[at], 'members': people});
      case 'GET invitations' when owner:
        return reply(invitations);
      case 'GET audit' when owner:
        return reply(audit);
      case 'POST leave':
        ledgers = [...ledgers]..removeAt(at);
        return okReply;
      case _ when !owner:
        return reply({'error': '沒有管理此帳本的權限'}, 403);
      case 'POST members':
        invitations = [
          ...invitations.where((i) => i['email'] != body['email']),
          {
            'id': 'i${invitations.length + 5}',
            'email': body['email'],
            'role': body['role'],
            'createdAt': ago(Duration.zero),
            'expiresAt': ago(const Duration(days: -7)),
          },
        ];
        return reply({
          'id': 'i',
          'email': body['email'],
          'role': body['role'],
        }, 201);
      case 'PATCH members':
        members[id] = [
          for (final m in people)
            m['id'] == body['userId'] ? {...m, 'role': body['role']} : m,
        ];
        return okReply;
      case 'DELETE members':
        members[id] = [
          for (final m in people)
            if (m['id'] != body['userId']) m,
        ];
        return okReply;
      case 'DELETE invitations':
        invitations = [
          for (final i in invitations)
            if (i['id'] != body['invitationId']) i,
        ];
        return okReply;
      case 'POST transfer':
        members[id] = [
          for (final m in people)
            {
              ...m,
              'role': m['id'] == body['userId']
                  ? 'owner'
                  : m['role'] == 'owner'
                  ? 'editor'
                  : m['role'],
            },
        ];
        ledgers = [...ledgers]..[at] = {...ledgers[at], 'role': 'editor'};
        return reply({'ok': true, 'newOwnerId': body['userId']});
    }
    return notFound;
  }
}
