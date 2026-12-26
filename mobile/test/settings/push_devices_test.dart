// 收通知的裝置：這支手機和打開過通知的瀏覽器，可以拿掉、傳測試。沒有真的發通知。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/platform/platform_info.dart';
import 'package:assetpilot/platform/push_service.dart';
import 'package:assetpilot/screens/settings/phone_notifications_screen.dart';
import 'package:assetpilot/screens/settings/push_devices.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_phone.dart';
import 'steps.dart';

const _list = 'GET /api/push/subscriptions';
const _phoneName = 'AssetPilot App（Android）';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late SettingsServer server;
  late FakePhone phone;

  setUp(() async {
    PlatformInfo.override = AppPlatform.android;
    server = SettingsServer()..browsers = pushBrowsers();
    phone = FakePhone(binding);
    await server.install();
    await ApiClient.instance.init();
    await ApiClient.instance.setActiveLedgerId(personalLedger);
  });
  tearDown(() => PlatformInfo.override = null);

  Future<void> open(WidgetTester tester) =>
      openPage(tester, const PhoneNotificationsScreen());
  Finder take(String name) => find.bySemanticsLabel('拿掉 $name');
  bool phoneOn(WidgetTester tester) =>
      tester.widget<ApSwitch>(find.byType(ApSwitch).first).value;

  test('從識別文字認出系統與瀏覽器，和網頁相同', () {
    String agent(String text) => browserName('Mozilla/5.0 $text');
    expect(
      agent('(Windows NT 10.0) Chrome/143.0 Safari/537.36 Edg/143.0'),
      'Windows · Edge',
    );
    expect(agent('(Macintosh; Intel Mac OS X) Safari/605'), 'Mac · Safari');
    expect(agent('(iPad; CPU OS 18 like Mac OS X) CriOS/143'), 'iPad · Chrome');
    expect(
      agent('(Linux; Android 14) SamsungBrowser/27.0 Chrome/125 Safari/537'),
      'Android · Samsung Internet',
    );
    expect(agent('(X11; CrOS x86_64) Chrome/143'), 'Chromebook · Chrome');
    expect(agent('(X11; Linux x86_64) Firefox/140.0'), 'Linux · Firefox');
    expect(agent('(Windows NT 10.0) Chrome/143 OPR/120'), 'Windows · Opera');
    expect(browserName(''), '認不出來的裝置');
  });

  testWidgets('這支手機在最前面，瀏覽器新的在前，寫上次收到、還沒收到、已經停了', (tester) async {
    await PushService.instance.turnOn('u1');
    await open(tester);
    expect(find.text(_phoneName), findsOneWidget);
    expect(find.text('這支手機・已打開'), findsOneWidget);
    double top(String name) => tester.getTopLeft(find.text(name)).dy;
    expect(top(_phoneName), lessThan(top('iPhone · Safari')));
    expect(top('iPhone · Safari'), lessThan(top('Windows · Chrome')));
    expect(top('Windows · Chrome'), lessThan(top('Android · Chrome')));
    expect(find.text('12 月 4 日 20:00 打開・還沒收到過'), findsOneWidget);
    expect(find.text('上次收到 昨天 20:00'), findsOneWidget);
    expect(find.text('送不到，已經停了'), findsOneWidget);
    expect(has('別支手機的 App 不會列在這裡'), findsOneWidget);
  });

  testWidgets('拿掉瀏覽器：先說是哪一台、會怎樣，取消就不動', (tester) async {
    await open(tester);
    await press(tester, take('Windows · Chrome'));
    expect(find.text('拿掉這台裝置？'), findsOneWidget);
    expect(find.text('它不會再收到推播通知'), findsOneWidget);
    expect(find.text('它不會被登出，帳目也不會變'), findsOneWidget);
    expect(has('要用那台裝置重新打開通知'), findsOneWidget);
    await press(tester, '先不要');
    expect(server.writes, isEmpty);

    await press(tester, take('Windows · Chrome'));
    await press(tester, '拿掉');
    expect(server.to('DELETE /api/push/subscriptions/p1'), hasLength(1));
    expect(find.text('已拿掉「Windows · Chrome」'), findsOneWidget);
    expect(take('Windows · Chrome'), findsNothing);
    expect(take('iPhone · Safari'), findsOneWidget);
  });

  testWidgets('已經在別處拿掉的，當成拿掉了', (tester) async {
    await open(tester);
    server
      ..browsers.removeAt(0)
      ..refused['DELETE /api/push/subscriptions/p1'] = (404, {'error': '不存在'});
    await press(tester, take('Windows · Chrome'));
    await press(tester, '拿掉');
    expect(find.text('已拿掉「Windows · Chrome」'), findsOneWidget);
    expect(take('Windows · Chrome'), findsNothing);
  });

  testWidgets('拿掉時沒收到回應：不說拿掉了，重讀清單', (tester) async {
    server.lost.add('DELETE /api/push/subscriptions/p1');
    await open(tester);
    final reads = server.to(_list).length;
    await press(tester, take('Windows · Chrome'));
    await press(tester, '拿掉');
    expect(has('已拿掉'), findsNothing);
    expect(has('不確定'), findsOneWidget);
    expect(server.to(_list).length, greaterThan(reads));
  });

  testWidgets('伺服器回的不是「做好了」時，也不說拿掉了', (tester) async {
    server.refused['DELETE /api/push/subscriptions/p1'] = (200, {});
    await open(tester);
    await press(tester, take('Windows · Chrome'));
    await press(tester, '拿掉');
    expect(has('已拿掉'), findsNothing);
    expect(has('不確定'), findsOneWidget);
  });

  testWidgets('拿掉這支手機和關掉開關一樣，之後可以再打開', (tester) async {
    await PushService.instance.turnOn('u1');
    await open(tester);
    expect(phoneOn(tester), isTrue);
    await press(tester, take(_phoneName));
    expect(find.text(_phoneName), findsNWidgets(2));
    expect(has('打開「在這支手機通知我」就好'), findsOneWidget);
    await press(tester, '拿掉');
    expect(server.pushPhone, isNull);
    expect(phone.registered, isFalse);
    expect(await PushService.instance.wanted('u1'), isFalse);
    expect(find.text('這支手機不再通知'), findsOneWidget);
    expect(find.text(_phoneName), findsNothing);
    expect(phoneOn(tester), isFalse);

    await press(tester, find.byType(ApSwitch).first);
    expect(phoneOn(tester), isTrue);
    expect(find.text(_phoneName), findsOneWidget);
    expect(server.pushPhone, isNotNull);
  });

  testWidgets('拿掉這支手機失敗時，通知還開著', (tester) async {
    await PushService.instance.turnOn('u1');
    server.refused['DELETE /api/push/device'] = (400, {'error': '現在不能關掉'});
    await open(tester);
    await press(tester, take(_phoneName));
    await press(tester, '拿掉');
    expect(find.text('現在不能關掉'), findsOneWidget);
    expect(phone.registered, isTrue);
    expect(await PushService.instance.wanted('u1'), isTrue);
  });

  testWidgets('關掉時沒收到回應、其實關好了：下次打開 App 不會又登記回去', (tester) async {
    final push = PushService.instance;
    await push.turnOn('u1');
    await open(tester);
    server.lost.add('DELETE /api/push/device');
    await press(tester, find.byType(ApSwitch).first);
    expect(server.pushPhone, isNull);
    expect(phoneOn(tester), isFalse);
    await push.sync('u1');
    expect(server.pushPhone, isNull);
    expect(phone.registered, isFalse);
    expect(await push.wanted('u1'), isFalse);
  });

  testWidgets('先看四個，按了才全部列出來', (tester) async {
    server.browsers = [
      for (var i = 0; i < 6; i++)
        pushBrowser('b$i', 'Windows Firefox/14$i', Duration(days: i + 1)),
    ];
    await open(tester);
    expect(take('Windows · Firefox'), findsNWidgets(4));
    await press(tester, '顯示全部 6 台');
    expect(take('Windows · Firefox'), findsNWidgets(6));
    await press(tester, '收起來');
    expect(take('Windows · Firefox'), findsNWidgets(4));
  });

  testWidgets('只有一台時，按鈕也自己念', (tester) async {
    server.browsers = pushBrowsers().take(1).toList();
    await open(tester);
    expect(
      tester.getSemantics(take('Windows · Chrome')),
      matchesSemantics(
        label: '拿掉 Windows · Chrome',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
  });

  const testAll = '傳送測試通知到瀏覽器';

  testWidgets('測試通知只傳到瀏覽器，說送到幾個，清單的時間跟著更新', (tester) async {
    await open(tester);
    expect(has('不會傳到手機 App'), findsOneWidget);
    await press(tester, testAll);
    expect(server.to('POST /api/push/test'), hasLength(1));
    expect(server.to('POST /api/push/device/test'), isEmpty);
    expect(has('測試通知送到 2 台裝置了'), findsOneWidget);
    expect(find.text('上次收到 今天 20:00'), findsNWidgets(2));
  });

  testWidgets('測試通知送不出去是明確的失敗，沒收到回應才說不確定', (tester) async {
    await open(tester);
    const step = 'POST /api/push/test';
    server.refused[step] = (502, {'error': '服務拒絕', 'code': 'PushFailed'});
    await press(tester, testAll);
    expect(find.text('測試通知送不出去：服務拒絕'), findsOneWidget);
    server.refused[step] = (
      409,
      {'error': '尚未訂閱任何裝置', 'code': 'NoSubscription'},
    );
    await press(tester, testAll);
    expect(has('沒有裝置收得到通知'), findsOneWidget);
    server.lost.add(step);
    await press(tester, testAll);
    expect(has('不確定有沒有送出去'), findsOneWidget);
    expect(has('測試通知送到'), findsNothing);
  });

  testWidgets('這支手機的測試通知被拒絕時，也說原因', (tester) async {
    await PushService.instance.turnOn('u1');
    server
      ..browsers = []
      ..refused['POST /api/push/device/test'] = (
        502,
        {'error': 'Google 拒絕', 'code': 'PushFailed'},
      );
    await open(tester);
    await press(tester, '傳送測試通知');
    expect(find.text('測試通知送不出去：Google 拒絕'), findsOneWidget);
  });

  testWidgets('測試時才知道這支手機已經被拿掉：開關跟著變成關閉，才能再打開', (tester) async {
    await PushService.instance.turnOn('u1');
    await open(tester);
    expect(phoneOn(tester), isTrue);
    server.pushPhone = null;
    await press(tester, '傳送測試通知');
    expect(has('先打開通知，再試一次'), findsOneWidget);
    expect(phoneOn(tester), isFalse);
  });

  testWidgets('一台都沒有時說明，也沒有測試的按鈕', (tester) async {
    server.browsers = [];
    await open(tester);
    expect(find.text('還沒有裝置'), findsOneWidget);
    expect(find.text(testAll), findsNothing);
  });

  testWidgets('網站沒有開放瀏覽器的通知：只留這支手機', (tester) async {
    server.admin['push'] = {'enabled': false, 'publicKey': ''};
    await PushService.instance.turnOn('u1');
    await open(tester);
    expect(has('還沒有開放瀏覽器的通知'), findsOneWidget);
    expect(find.text(_phoneName), findsOneWidget);
    expect(take('Windows · Chrome'), findsNothing);
    expect(find.text('還沒有裝置'), findsNothing);
  });

  testWidgets('讀不到時可以重試，之前讀到的留著', (tester) async {
    server.broken.add('/api/push/subscriptions');
    await open(tester);
    expect(find.text('讀不到收通知的裝置'), findsOneWidget);
    expect(find.text('還沒有裝置'), findsNothing);
    server.broken.clear();
    await press(tester, '再試一次');
    expect(take('Windows · Chrome'), findsOneWidget);
    server.refused[_list] = (200, {'ok': true});
    await press(tester, find.byTooltip('重新讀取：收通知的裝置'));
    expect(find.text('讀不到收通知的裝置'), findsOneWidget);
    expect(take('Windows · Chrome'), findsOneWidget);
  });

  testWidgets('伺服器比較舊、沒有這份清單時，說要更新', (tester) async {
    server.refused[_list] = (404, {'error': 'Not Found'});
    await open(tester);
    expect(has('伺服器還是舊的版本'), findsOneWidget);
    expect(find.text('讀不到收通知的裝置'), findsNothing);
    expect(find.text('帳單到期'), findsOneWidget);
  });

  testWidgets('沒有網路時說沒有改', (tester) async {
    await open(tester);
    server.down = true;
    ConnectivityService.instance.isOnline.value = false;
    await press(tester, take('Windows · Chrome'));
    await press(tester, '拿掉');
    expect(has('已拿掉'), findsNothing);
    expect(has('沒有網路'), findsOneWidget);
  });

  testWidgets('改了要通知哪些，說改成怎樣；沒存成就不說', (tester) async {
    await open(tester);
    Finder toggle(String title) => find.descendant(
      of: find.ancestor(
        of: find.text(title),
        matching: find.byType(ApSwitchRow),
      ),
      matching: find.byType(ApSwitch),
    );
    await press(tester, toggle('股利發放'));
    expect(find.text('「股利發放」會通知你'), findsOneWidget);
    await press(tester, toggle('帳單到期'));
    expect(find.text('「帳單到期」不再通知'), findsOneWidget);
    await tester.pump(const Duration(seconds: 12));
    server.refused['PUT /api/push/preferences'] = (500, {'error': '內部錯誤'});
    await press(tester, toggle('股利發放'));
    expect(find.byType(SnackBar), findsNothing);
  });
}
