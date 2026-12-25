// 假伺服器的後台部分：權限、只改送來的欄位、要確認身分的動作。
import 'package:http/http.dart' as http;

import 'settings_fixture.dart';

extension AdminAnswers on SettingsServer {
  http.Response answerAdmin(http.Request request, String path, Json body) {
    if (user['isAdmin'] != true) return reply({'error': '需要管理員權限'}, 403);
    final name = path.substring('/api/admin/'.length);
    if (request.method == 'GET') {
      if (name == 'login-audit' &&
          request.url.queryParameters['scope'] == 'admin-self') {
        return reply({'scope': 'admin-self', 'logs': admin['own-logins']});
      }
      return admin.containsKey(name) ? reply(admin[name]) : notFound;
    }
    if (user['isSuperAdmin'] != true) {
      return reply({'error': '一般管理員僅具讀取權限，無法執行此操作'}, 403);
    }
    switch ('${request.method} $name') {
      case 'PUT system-settings':
        final settings = admin['system-settings'] as Json;
        for (final MapEntry(:key, :value) in body.entries) {
          settings[key] = value == '' || (key.endsWith('Bytes') && value == 0)
              ? null
              : value;
        }
        return reply({
          'success': true,
          ...{...settings}..removeWhere((key, _) => key.contains('Last')),
        });
      case 'POST stock-price-update/run-now':
        return reply({
          'status': 'completed',
          'updatedSymbols': 11,
          'totalSymbols': 12,
          'updatedRows': 28,
          'failed': 1,
        });
      case 'POST transaction-photos/compress':
        return reply({
          'scanned': 40,
          'recompressed': 31,
          'skipped': 9,
          'failed': 0,
          'bytesBefore': 90 * 1024 * 1024,
          'bytesAfter': 20 * 1024 * 1024,
          'errors': <Object>[],
        });
      case 'POST transaction-photos/encrypt':
        return reply({
          'enabled': true,
          'scanned': 40,
          'encrypted': 12,
          'alreadyEncrypted': 28,
          'skipped': 0,
          'failed': 0,
          'errors': <Object>[],
        });
      case 'POST server-time/ntp-sync':
        (admin['server-time'] as Json)['offsetMs'] = 240;
        return reply({
          'success': true,
          'dryRun': false,
          'host': 'time.google.com',
          'offsetMs': 240,
        });
      case 'PUT server-time':
        (admin['server-time'] as Json)['offsetMs'] = 0;
        return okReply;
    }
    if (name.startsWith('users/')) {
      final id = name.split('/').last;
      final users = (admin['users'] as List).cast<Json>();
      final at = users.indexWhere((u) => u['id'] == id);
      if (staleLogin &&
          (request.method == 'DELETE' || body['isAdmin'] == true)) {
        return reply({
          'error': '為了安全，請重新登入，並在五分鐘內再操作一次',
          'reauthRequired': true,
          'reauth': 'login',
        }, 403);
      }
      if (at < 0) return reply({'error': '使用者不存在'}, 404);
      if (request.method == 'DELETE') {
        admin['users'] = [...users]..removeAt(at);
        return okReply;
      }
      final next = {
        ...users[at],
        'isAdmin': body['isAdmin'],
        'adminRole': body['isAdmin'] == true ? body['adminRole'] : '',
        'isSuperAdmin': body['isAdmin'] == true && body['adminRole'] == 'super',
      };
      admin['users'] = [...users]..[at] = next;
      return reply(next);
    }
    return notFound;
  }
}
