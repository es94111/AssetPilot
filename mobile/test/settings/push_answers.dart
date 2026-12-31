// 通知的假伺服器：這支手機、要通知哪些、打開過通知的瀏覽器。照 server/internal/push/http.go。
import 'package:http/http.dart' as http;

import 'settings_rows.dart';

const _windows = 'Windows NT 10.0; Win64; x64';
const _chrome = 'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0';

Json pushBrowser(
  String id,
  String agent,
  Duration opened, {
  Duration? last,
  bool stopped = false,
}) => {
  'id': id,
  'endpointHost': 'push.example.com',
  'userAgent': agent,
  'createdAt': ago(opened),
  'lastSuccessAt': last == null ? null : ago(last),
  'failureCount': stopped ? 10 : 0,
  'disabled': stopped,
  'isCurrent': false,
};

/// 伺服器照加入的先後回，不是畫面的順序。
List<Json> pushBrowsers() => [
  pushBrowser(
    'p1',
    'Mozilla/5.0 ($_windows) $_chrome Safari/537.36',
    const Duration(days: 40),
    last: const Duration(days: 1),
  ),
  pushBrowser(
    'p2',
    'Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) '
        'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Safari/604.1',
    const Duration(days: 20),
  ),
  pushBrowser(
    'p3',
    'Mozilla/5.0 (Linux; Android 10; K) $_chrome Mobile Safari/537.36',
    const Duration(days: 200),
    last: const Duration(days: 90),
    stopped: true,
  ),
];

mixin PushAnswers {
  /// 網站有沒有開放、登記了哪一支手機、要通知哪些。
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
    'ledger': true,
  };
  List<Json> browsers = [];

  http.Response? answerPush(String method, String path, Json body) {
    const list = '/api/push/subscriptions';
    if (method == 'DELETE' && path.startsWith('$list/')) {
      final id = Uri.decodeComponent(path.split('/').last);
      final before = browsers.length;
      browsers = [
        for (final row in browsers)
          if (row['id'] != id) row,
      ];
      return reply({'ok': true, 'removed': before - browsers.length});
    }
    switch ('$method $path') {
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
      case 'GET $list':
        return reply({
          'subscriptions': browsers,
          'maxSubscriptions': 20,
          'count': browsers.length,
        });
      case 'POST /api/push/test':
        final live = browsers.where((row) => row['disabled'] != true).toList();
        if (live.isEmpty) {
          return reply({'error': '尚未訂閱任何裝置', 'code': 'NoSubscription'}, 409);
        }
        for (final row in live) {
          row['lastSuccessAt'] = ago(Duration.zero);
        }
        return reply({'ok': true, 'delivered': live.length, 'expired': 0});
    }
    return null;
  }
}
