// 手機通知：打開、關掉、被系統擋住、網站沒有開放，以及登出、換人之後手機要安靜。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/platform/platform_info.dart';
import 'package:assetpilot/platform/push_service.dart';
import 'package:assetpilot/screens/settings/phone_notifications_screen.dart';
import 'package:assetpilot/screens/settings_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'steps.dart';

/// 手機系統的替身。
class FakePhone {
  FakePhone(TestWidgetsFlutterBinding binding) {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      PushService.channel,
      (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'status':
            return status;
          case 'request':
            status = answer ? 'granted' : 'denied';
            return answer;
          case 'register':
            options = call.arguments;
            if (broken != null) {
              throw PlatformException(code: 'REGISTER_FAILED', message: broken);
            }
            registered = true;
            return token;
          case 'unregister':
            registered = false;
        }
        return null;
      },
    );
    addTearDown(
      () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
        PushService.channel,
        null,
      ),
    );
  }

  String status = 'unknown';
  String token = 'phone-token-1';
  bool answer = true;
  bool registered = false;
  String? broken;
  Object? options;
  final calls = <String>[];
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late SettingsServer server;
  late FakePhone phone;
  final push = PushService.instance;

  setUp(() async {
    PlatformInfo.override = AppPlatform.android;
    server = SettingsServer();
    phone = FakePhone(binding);
    await server.install();
    await ApiClient.instance.init();
    await ApiClient.instance.setActiveLedgerId(personalLedger);
  });
  tearDown(() => PlatformInfo.override = null);

  Finder toggle(String title) => find.descendant(
    of: find.ancestor(of: find.text(title), matching: find.byType(ApSwitchRow)),
    matching: find.byType(ApSwitch),
  );
  bool isOn(WidgetTester tester, String title) =>
      tester.widget<ApSwitch>(toggle(title)).value;

  const phoneSwitch = '在這支手機通知我';

  testWidgets('打開通知：先問權限，再登記，最後可以傳一則測試', (tester) async {
    await openPage(tester, const PhoneNotificationsScreen());
    expect(isOn(tester, phoneSwitch), isFalse);
    expect(phone.calls, isNot(contains('request')), reason: '沒有按以前不問');
    expect(find.text('傳送測試通知'), findsNothing);

    await press(tester, toggle(phoneSwitch));
    expect(isOn(tester, phoneSwitch), isTrue);
    expect(find.text('這支手機會通知你'), findsOneWidget);
    expect(server.pushPhone, {'platform': 'android', 'token': 'phone-token-1'});
    expect((phone.options! as Map)['projectId'], 'demo');

    await press(tester, '傳送測試通知');
    expect(server.to('POST /api/push/device/test'), hasLength(1));

    await press(tester, toggle(phoneSwitch));
    expect(isOn(tester, phoneSwitch), isFalse);
    expect(server.pushPhone, isNull);
    expect(phone.registered, isFalse);
    expect(await push.wanted('u1'), isFalse);
  });

  testWidgets('使用者不允許：說明到哪裡打開，從系統設定回來就會登記', (tester) async {
    phone.answer = false;
    await openPage(tester, const PhoneNotificationsScreen());
    await press(tester, toggle(phoneSwitch));
    expect(has('手機擋住了 AssetPilot 的通知'), findsOneWidget);
    expect(has('還沒有按「允許」'), findsNothing, reason: '同一件事不說兩次');
    expect(server.pushPhone, isNull);
    await press(tester, '打開系統設定');
    expect(phone.calls.last, 'openSettings');

    phone.status = 'granted';
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(has('手機擋住了'), findsNothing);
    await press(tester, toggle(phoneSwitch));
    expect(isOn(tester, phoneSwitch), isTrue);
  });

  testWidgets('網站沒有開放時沒有開關，舊版伺服器也一樣', (tester) async {
    server.pushSite = {'android': false, 'ios': true, 'firebase': null};
    await openPage(tester, const PhoneNotificationsScreen());
    expect(has('這個網站沒有開放這支手機的通知'), findsOneWidget);
    expect(find.text(phoneSwitch), findsNothing);
    expect(find.text('帳單到期'), findsOneWidget);

    server.refused['GET /api/push/device'] = (404, {'error': 'Not found'});
    await openPage(tester, const PhoneNotificationsScreen());
    expect(has('這個網站沒有開放這支手機的通知'), findsOneWidget);
    expect(find.text('讀不到通知的狀態'), findsNothing);

    server.refused['GET /api/push/device'] = (500, {'error': '內部錯誤'});
    await openPage(tester, const PhoneNotificationsScreen());
    expect(find.text('讀不到通知的狀態'), findsOneWidget);
  });

  testWidgets('登記失敗時說原因，開關回到關閉', (tester) async {
    phone.broken = 'Google 沒有回應';
    await openPage(tester, const PhoneNotificationsScreen());
    await press(tester, toggle(phoneSwitch));
    expect(find.text('還沒有打開：Google 沒有回應'), findsOneWidget);
    expect(isOn(tester, phoneSwitch), isFalse);
    expect(await push.wanted('u1'), isFalse);
  });

  testWidgets('要通知哪些：按了就存，沒存成會換回來', (tester) async {
    await openPage(tester, const PhoneNotificationsScreen());
    expect(isOn(tester, '股利發放'), isFalse);
    await press(tester, toggle('股利發放'));
    expect(server.sent('PUT /api/push/preferences').single, {'dividend': true});
    expect(isOn(tester, '股利發放'), isTrue);
    server.refused['PUT /api/push/preferences'] = (500, {'error': '內部錯誤'});
    await press(tester, toggle('帳單到期'));
    expect(isOn(tester, '帳單到期'), isTrue);
  });

  testWidgets('設定首頁寫著現在收不收得到', (tester) async {
    await openPage(tester, SettingsScreen(onLoggedOut: () {}));
    expect(find.text('沒有打開'), findsOneWidget);
    await push.turnOn('u1');
    await openPage(tester, SettingsScreen(onLoggedOut: () {}));
    expect(find.text('已打開'), findsWidgets);
    phone.status = 'denied';
    await openPage(tester, SettingsScreen(onLoggedOut: () {}));
    expect(find.text('被手機擋住'), findsOneWidget);
  });

  test('每次打開 App 都重新登記，識別碼換了伺服器才會知道', () async {
    await push.turnOn('u1');
    phone.token = 'phone-token-2';
    await push.sync('u1');
    expect(server.pushPhone!['token'], 'phone-token-2');
    // 使用者在系統設定關掉，就不登記，也不會吵他。
    phone
      ..status = 'denied'
      ..token = 'phone-token-3';
    await push.sync('u1');
    expect(server.pushPhone!['token'], 'phone-token-2');
    server.down = true;
    phone.status = 'granted';
    await push.sync('u1');
  });

  test('換一個人登入，沒有打開過通知的不登記，手機也要安靜', () async {
    await push.turnOn('u1');
    server.requests.clear();
    await push.sync('u2');
    expect(phone.registered, isFalse);
    expect(server.writes, isEmpty);
    // 原本的人再登入，照他的選擇恢復。
    await push.sync('u1');
    expect(phone.registered, isTrue);
  });

  test('登出不用網路也會取消登記，記得這個人的選擇', () async {
    await push.turnOn('u1');
    server.down = true;
    await ApiClient.instance.logout();
    await pumpEventQueue();
    expect(phone.registered, isFalse);
    expect(await push.wanted('u1'), isTrue);
  });

  /// 登記到一半停住，等 [Completer] 完成才拿到識別碼。
  Completer<String> holdRegister() {
    final token = Completer<String>();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      PushService.channel,
      (call) async => switch (call.method) {
        'status' => 'granted',
        'register' => await token.future,
        _ => null,
      },
    );
    return token;
  }

  test('登記到一半登出，識別碼不能算到下一個人身上', () async {
    await push.turnOn('u1');
    server.requests.clear();
    final token = holdRegister();
    final syncing = push.sync('u1');
    await pumpEventQueue();
    await ApiClient.instance.logout();
    token.complete('phone-token-late');
    await syncing;
    expect(server.to('PUT /api/push/device'), isEmpty);
  });

  test('登記到一半換人登入，識別碼不能算到下一個人身上', () async {
    await push.turnOn('u1');
    server.requests.clear();
    final token = holdRegister();
    final syncing = push.sync('u1');
    await pumpEventQueue();
    final before = ApiClient.instance.loginCount;
    // 登入的最後一步不經過 testClientFactory，要用 zone 換掉。
    await http.runWithClient(
      () => ApiClient.instance.exchangeAppAuthTicket('ticket'),
      () => MockClient(
        (_) async => http.Response(
          '{}',
          200,
          headers: {'set-cookie': 'authToken=other; Path=/'},
        ),
      ),
    );
    expect(ApiClient.instance.loginCount, isNot(before));
    token.complete('phone-token-late');
    await syncing;
    expect(server.to('PUT /api/push/device'), isEmpty);
  });

  test('打開到一半就關掉，不會又登記回去', () async {
    final token = holdRegister();
    final turning = expectLater(
      push.turnOn('u1'),
      throwsA(isA<PushRegisterFailed>()),
    );
    await pumpEventQueue();
    await push.turnOff('u1');
    token.complete('phone-token-late');
    await turning;
    expect(server.pushPhone, isNull);
    expect(await push.wanted('u1'), isFalse);
  });

  test('一直等不到 Google 時會放棄', () {
    final before = PushService.patience;
    addTearDown(() => PushService.patience = before);
    PushService.patience = const Duration(milliseconds: 20);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      PushService.channel,
      (call) => call.method == 'status'
          ? Future.value('granted')
          : Completer<Object?>().future,
    );
    return expectLater(push.turnOn('u1'), throwsA(isA<PushRegisterFailed>()));
  });
}
