// 「更多」和版本資訊測試共用的假伺服器。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/more_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/tx_fixture.dart' show Json, reply;

/// 登入在 [ledgerId]，空字串是個人帳本。回傳打過的「方法 路徑」。
Future<List<String>> signIn(
  WidgetTester tester, {
  String ledgerId = '',
  bool readOnly = false,
  bool online = true,
  Json? changelog,
}) async {
  final calls = <String>[];
  SharedPreferences.setMockInitialValues({'authCookie': 'authToken=test'});
  FlutterSecureStorage.setMockInitialValues({});
  ApiClient.testClientFactory = () => MockClient((request) async {
    calls.add('${request.method} ${request.url.path}');
    if (!online) {
      throw http.ClientException('Failed host lookup', request.url);
    }
    return switch (request.url.path) {
      '/api/ledgers' => reply([
        {'id': '', 'name': '', 'role': 'owner', 'isPersonal': true},
        {
          'id': 'home',
          'name': '我們家',
          'role': 'viewer',
          'isShared': true,
          'memberCount': 3,
        },
      ]),
      '/api/changelog' when changelog != null => reply(changelog),
      _ => reply({'success': true}),
    };
  });
  addTearDown(() => ApiClient.testClientFactory = null);
  await tester.runAsync(ApiClient.instance.init);
  await ApiClient.instance.setActiveLedgerId(ledgerId, readOnly: readOnly);
  addTearDown(() => ApiClient.instance.setActiveLedgerId(''));
  return calls;
}

/// 連不上時 `ApiClient` 會隔幾秒自己再試，等它試完。
Future<void> waitForRetries(WidgetTester tester) async {
  for (var n = 0; n < 6; n++) {
    await tester.pump(const Duration(seconds: 1));
  }
  await tester.pumpAndSettle();
}

/// 接住打開瀏覽器或商店的網址。
List<String> catchLinks(WidgetTester tester, {bool opens = true}) {
  final opened = <String>[];
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
    call,
  ) async {
    if (call.method == 'launch') {
      opened.add('${(call.arguments as Map)['url']}');
    }
    return opens;
  });
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      null,
    ),
  );
  return opened;
}

MoreScreen morePage({
  List<String>? went,
  VoidCallback? onLoggedOut,
  List<String> pinned = const ['home', 'transactions', 'stocks'],
}) => MoreScreen(
  onLoggedOut: onLoggedOut ?? () {},
  onLedgerChanged: () {},
  pinnedDestinationIds: pinned,
  onEditNavigation: () => went?.add('edit'),
  onNavigate: (id) => went?.add(id),
);
