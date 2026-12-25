// 通知擷取測試共用的假手機與假伺服器。設定的欄位照 server/internal/notices/http.go。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/platform/notification_capture.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/tx_fixture.dart' show Json, reply;

const noticeOwner = 'user-1';

Json noticeConfig({bool available = true, String revision = 'r1'}) => {
  'available': available,
  'origin': available ? 'https://api.example.com' : '',
  'model': available ? 'small-model' : '',
  'revision': available ? revision : '',
  'sources': [
    _source('line-pay', 'LINE Pay', 'payment', ['LINE Pay']),
    _source('google-wallet', 'Google 錢包', 'payment', []),
    _source('cathay', '國泰世華', 'bank', ['國泰世華CUBE', 'CUBE']),
    _source('esun-bank', '玉山銀行', 'bank', ['玉山行動銀行', 'E.SUN Mobile Banking']),
  ],
};

Json _source(String id, String name, String group, List<String> apps) => {
  'id': id,
  'name': name,
  'group': group,
  'appNames': apps,
  'availability': apps.isEmpty ? 'unavailable' : 'unverified',
};

Json noticeDraft(
  String id, {
  String source = 'LINE Pay',
  String? merchant = '巷口小吃',
  String status = 'ready',
  String? amount = '185',
  String currency = 'TWD',
  bool duplicate = false,
}) => {
  'id': id.padRight(32, '0'),
  'sourceName': source,
  'merchant': merchant,
  'status': status,
  'amount': amount,
  'currency': currency,
  'possibleDuplicate': duplicate,
  'receivedAt': '2026-12-24T04:18:00Z',
};

class NoticePhone {
  /// null 是連不上。
  Json? config = noticeConfig();

  /// 同意後，伺服器給不給授權。
  http.Response grant = reply({'token': 'grant-1', 'revision': 'r1'});
  String? revision;
  String? lastStatus;
  String? lastReceivedAt;
  List<Json> drafts = [];

  /// 依序收到的動作，手機的和伺服器的都算。
  final calls = <String>[];
  Map<Object?, Object?>? enabled;

  late final client = MockClient((request) async {
    if (request.method != 'GET') calls.add('server ${request.method}');
    return switch ((request.method, request.url.path)) {
      ('GET', '/api/app/notification-capture') =>
        config == null
            ? throw http.ClientException('Failed host lookup', request.url)
            : reply(config),
      ('PUT', '/api/app/notification-capture') => grant,
      ('DELETE', '/api/app/notification-capture') => reply({'success': true}),
      _ => reply({'error': '沒有這個路徑'}, 404),
    };
  });

  Json get snapshot => {
    'ownerId': noticeOwner,
    'revision': ?revision,
    'lastStatus': ?lastStatus,
    'lastReceivedAt': ?lastReceivedAt,
    'drafts': drafts,
  };

  Future<void> install(WidgetTester tester) async {
    const channel = MethodChannel('assetpilot/notification_capture');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'snapshot') return snapshot;
      calls.add('phone ${call.method}');
      switch (call.method) {
        case 'enable':
          enabled = call.arguments as Map;
          revision = enabled!['revision'] as String;
          return true;
        case 'disable':
          revision = null;
        case 'openShortcuts':
          return true;
      }
      return null;
    });
    SharedPreferences.setMockInitialValues({'authCookie': 'authToken=t'});
    await tester.runAsync(ApiClient.instance.init);
    ApiClient.testClientFactory = () => client;
    NotificationCapturePlatform.supported.value = true;
    NotificationCapturePlatform.snapshot.value =
        NotificationCaptureSnapshot.fromMap(snapshot);
    addTearDown(() {
      ApiClient.testClientFactory = null;
      NotificationCapturePlatform.supported.value = false;
      NotificationCapturePlatform.snapshot.value =
          const NotificationCaptureSnapshot();
      messenger.setMockMethodCallHandler(channel, null);
    });
  }
}
