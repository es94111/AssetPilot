// 定期寄送測試用的假伺服器，欄位、狀態碼與說法照 server/internal/statsreport。
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'report_fixture.dart';

export 'report_fixture.dart';

const personalLedger = 'personal:u1';

Json schedule(
  String id, {
  String ledgerId = personalLedger,
  String freq = 'monthly',
  int hour = 9,
  int minute = 0,
  int weekday = 1,
  int dayOfMonth = 1,
  bool enabled = true,
  bool notifyEmail = true,
  DateTime? lastRun,
  String lastSummary = '',
}) => {
  'id': id,
  'userId': 'u1',
  'ledgerId': ledgerId,
  'freq': freq,
  'hour': hour,
  'minute': minute,
  'weekday': weekday,
  'dayOfMonth': dayOfMonth,
  'enabled': enabled,
  'notifyEmail': notifyEmail,
  'lastRun': lastRun?.millisecondsSinceEpoch ?? 0,
  'lastSummary': lastSummary,
  'createdAt': 1000,
  'updatedAt': 1000,
};

Json ledgerRow(String id, String name, {String role = 'owner'}) => {
  'id': id,
  'name': name,
  'isShared': id != personalLedger,
  'isPersonal': id == personalLedger,
  'ownerUserId': 'u1',
  'role': role,
  'memberCount': id == personalLedger ? 1 : 2,
  'createdAt': 1000,
  'timezone': 'Asia/Taipei',
};

class ScheduleServer extends ReportServer {
  List<Json> schedules = [
    schedule(
      'rs_1',
      lastRun: DateTime.utc(2026, 12, 1, 1, 3),
      lastSummary:
          '2026-12-01T01:03:05.000Z 排程：Email 成功(resend)'
          '（完成於 2026-12-01T01:03:06.000Z）',
    ),
    schedule(
      'rs_2',
      ledgerId: 'home',
      freq: 'weekly',
      hour: 20,
      minute: 30,
      weekday: 0,
      lastRun: DateTime.utc(2026, 12, 20, 13),
      lastSummary:
          '2026-12-20T13:00:00.000Z 排程：寄信服務未設定'
          '（請設定 EMAIL_PROVIDER_PRIMARY 環境變數）',
    ),
    schedule('rs_3', freq: 'daily', hour: 7, enabled: false),
  ];
  @override
  List<Json> ledgers = [
    ledgerRow(personalLedger, ''),
    ledgerRow('home', '我們家'),
    ledgerRow('club', '登山社', role: 'viewer'),
  ];
  bool admin = false;

  /// 只能查看的管理員。
  bool viewerAdmin = false;
  (int, Json) test = (
    200,
    {
      'status': 'completed',
      'sent': 1,
      'failed': 0,
      'skipped': 0,
      'provider': 'resend',
      'channels': ['email'],
    },
  );

  Json get _me => {
    'user': {
      'id': 'u1',
      'email': 'demo@example.com',
      'displayName': '小明',
      'isAdmin': admin || viewerAdmin,
      'adminRole': admin
          ? 'super'
          : viewerAdmin
          ? 'readonly'
          : '',
      'isSuperAdmin': admin,
      'themeMode': 'system',
      'hasPassword': true,
      'googleLinked': false,
      'appleLinked': false,
      'avatarUrl': '',
      'defaultCurrency': 'TWD',
    },
  };

  @override
  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    final own =
        path == '/api/auth/me' ||
        path == '/api/ledgers' ||
        path.contains('/report-schedules');
    if (!own || down || broken.contains(path)) return super.handle(request);
    requests.add(request);
    final step = '${request.method} $path';
    if (refused.remove(step) case (final status, final body)?) {
      return reply(body, status);
    }
    final result = _answer(request, path);
    if (lost.remove(step)) throw const SocketException('lost');
    return result;
  }

  http.Response _answer(http.Request request, String path) {
    if (path == '/api/auth/me') return reply(_me);
    if (path == '/api/ledgers') return reply(ledgers);
    if (path.endsWith('/run-now')) {
      if (!admin) return reply({'error': '需要管理員權限'}, 403);
      return reply(test.$2, test.$1);
    }
    if (request.method == 'GET') return reply(schedules);
    final body = request.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(request.body) as Json;
    if (request.method == 'POST') {
      final row = {...schedule('rs_new${schedules.length}'), ...body};
      schedules = [...schedules, row];
      return reply(row, 201);
    }
    final id = path.split('/').last;
    final at = schedules.indexWhere((row) => row['id'] == id);
    if (at < 0) return reply({'error': '排程不存在或無權限'}, 404);
    if (request.method == 'DELETE') {
      schedules = [...schedules]..removeAt(at);
      return http.Response('', 204);
    }
    final row = {...schedules[at], ...body};
    schedules = [...schedules]..[at] = row;
    return reply(row);
  }
}
