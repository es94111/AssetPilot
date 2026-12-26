// 後台服務設定的假伺服器：寄信、報表寄送、通知辨識。欄位、狀態碼與說法照
// server/internal 的 adminsystem、statsreport、notices、push。其他路徑交給 SettingsServer。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/admin/admin_parts.dart' show AdminJob;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../settings_fixture.dart';

export '../settings_fixture.dart';

const schedulePath = '/api/admin/report-schedules';
const aiPath = '/api/admin/notification-ai';
const mailPath = '/api/admin/test-email';

Json report(
  String id, {
  String user = 'u1',
  String freq = 'daily',
  int hour = 9,
  int minute = 0,
  int weekday = 1,
  int day = 1,
  bool enabled = true,
  bool email = true,
  int lastRun = 0,
  String summary = '',
}) => {
  'id': id,
  'userId': user,
  'freq': freq,
  'hour': hour,
  'minute': minute,
  'weekday': weekday,
  'dayOfMonth': day,
  'enabled': enabled && email,
  'notifyEmail': email,
  'lastRun': lastRun,
  'lastSummary': summary,
  'createdAt': 1000,
  'updatedAt': 1000,
};

List<Json> demoReports() => [
  report(
    'rs_1',
    minute: 30,
    lastRun: ago(const Duration(hours: 11)),
    summary:
        '2026-12-24T01:30:00.000Z 排程：Email 成功（resend）'
        '（完成於 2026-12-24T01:30:04.000Z）',
  ),
  report(
    'rs_2',
    user: 'u2',
    freq: 'monthly',
    day: 0,
    lastRun: ago(const Duration(days: 24)),
    summary:
        '2026-11-30T01:00:00.000Z 排程：Email 失敗（完成於 2026-11-30T01:00:09.000Z）'
        ' | 錯誤：smtp: 535 authentication failed',
  ),
  report('rs_3', user: 'u3', freq: 'weekly', weekday: 5, enabled: false),
  report('rs_4', user: 'gone', email: false),
];

class ServiceServer extends SettingsServer {
  List<Json> get reports => (admin['report-schedules'] as List).cast();
  set reports(List<Json> rows) => admin['report-schedules'] = rows;
  Json ai = {
    'endpoint': 'https://api.example.com/v1/chat/completions',
    'model': 'demo-mini',
    'enabled': true,
    'version': 3,
    'hasApiKey': true,
    'canStoreKey': true,
  };
  bool android = true, ios = false;

  /// 沒有手機通知的舊伺服器。
  bool noPhones = false;

  /// 立即寄送的結果。
  Json sendResult = {
    'status': 'completed',
    'sent': 1,
    'failed': 0,
    'skipped': 0,
    'channels': ['Email 成功（resend）'],
    'reason': '',
    'provider': 'resend',
  };

  /// 有值時這些動作等到它完成才回應。
  Completer<void>? hold;

  /// 做完了，但回應是閘道的錯誤網頁或看不懂的內容。只發生一次。
  final garbled = <String, http.Response>{};
  final _refs = <String, String>{};

  @override
  Future<void> install() async {
    admin['report-schedules'] = demoReports();
    await super.install();
    AdminJob.mail.reset();
    AdminJob.report.reset();
    final rest = ApiClient.testClientFactory!;
    ApiClient.testClientFactory = () => MockClient((request) async {
      final path = request.url.path, step = '${request.method} $path';
      final ours =
          path.startsWith(schedulePath) ||
          path == aiPath ||
          path == mailPath ||
          path == '/api/push/device';
      if (!ours || down || broken.contains(path)) {
        final copy = http.Request(request.method, request.url)
          ..headers.addAll(request.headers)
          ..bodyBytes = request.bodyBytes;
        return http.Response.fromStream(await rest().send(copy));
      }
      requests.add(request);
      if (request.method != 'GET') await hold?.future;
      if (refused.remove(step) case (final status, final body)?) {
        return reply(body, status);
      }
      final answer = _service(request, path, step);
      if (lost.remove(step)) throw const SocketException('lost');
      return garbled.remove(step) ?? answer;
    });
  }

  http.Response _service(http.Request request, String path, String step) {
    if (path == '/api/push/device') {
      return noPhones
          ? http.Response('<html>404</html>', 404)
          : reply({'android': android, 'ios': ios, 'registered': false});
    }
    final body = request.body.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(request.body) as Json;
    if (request.method != 'GET' && user['isSuperAdmin'] != true) {
      return reply({'error': '一般管理員僅具讀取權限，無法執行此操作'}, 403);
    }
    switch (step) {
      case 'POST $mailPath':
        return reply({
          'success': true,
          'provider': 'resend',
          'to': user['email'],
        });
      case 'GET $aiPath':
        return reply(ai);
      case 'POST $aiPath':
        return reply({'success': true});
      case 'PUT $aiPath':
        return _saveAi(body);
      case 'GET $schedulePath':
        return reply(reports);
      case 'POST $schedulePath':
        final ref = '${body['clientRef'] ?? ''}';
        if (_refs[ref] case final id?) {
          final old = reports.firstWhere((r) => r['id'] == id);
          return reply({...old, 'inserted': false}, 201);
        }
        final row = report(
          'rs_${reports.length + 10}',
          user: '${body['userId']}',
          freq: '${body['freq']}',
          hour: body['hour'] as int,
          minute: body['minute'] as int,
          weekday: body['weekday'] as int,
          day: body['dayOfMonth'] as int,
        );
        reports = [...reports, row];
        if (ref.isNotEmpty) _refs[ref] = '${row['id']}';
        return reply({...row, 'inserted': true}, 201);
    }
    final id = path.split('/')[4];
    final at = reports.indexWhere((r) => r['id'] == id);
    if (path.endsWith('/run-now')) return reply(sendResult);
    if (at < 0) return reply({'error': '排程不存在'}, 404);
    if (request.method == 'DELETE') {
      reports = [...reports]..removeAt(at);
      return http.Response('', 204);
    }
    final next = {...reports[at], ...body};
    if (next['enabled'] == true && next['notifyEmail'] != true) {
      return reply({'error': '請先啟用 Email 報表'}, 400);
    }
    reports = [...reports]..[at] = next;
    // 後台修改後的回應沒有 minute。
    return reply({...next}..remove('minute'));
  }

  http.Response _saveAi(Json body) {
    if (body['version'] != ai['version']) {
      return reply({'error': '設定已被更新，請重新載入後再儲存。'}, 409);
    }
    final sent = body.containsKey('apiKey');
    if (!sent &&
        body['endpoint'] != ai['endpoint'] &&
        ai['hasApiKey'] == true) {
      return reply({'error': '更換 API 網址時，請重新輸入 API Key。'}, 400);
    }
    final hasKey = sent ? body['apiKey'] != null : ai['hasApiKey'] == true;
    if (body['enabled'] == true && !hasKey) {
      return reply({'error': '啟用前請設定可使用的 API Key。'}, 400);
    }
    ai = {
      ...ai,
      'endpoint': body['endpoint'],
      'model': body['model'],
      'enabled': body['enabled'],
      'version': (ai['version'] as int) + 1,
      'hasApiKey': hasKey,
    };
    return reply(ai);
  }
}
