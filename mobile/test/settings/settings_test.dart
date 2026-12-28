// 設定首頁、帳號與安全：右邊的值、每一個動作送出什麼、沒做成時怎麼說。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/app.dart' show themeMode;
import 'package:assetpilot/screens/security_screens.dart';
import 'package:assetpilot/screens/settings/account_safety.dart';
import 'package:assetpilot/screens/settings/confirm_identity.dart';
import 'package:assetpilot/screens/settings/settings_words.dart';
import 'package:assetpilot/screens/settings_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:assetpilot/screens/settings/zone_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'steps.dart';

void main() {
  late SettingsServer server;
  setUp(() async {
    server = SettingsServer();
    await server.install();
    await ApiClient.instance.setActiveLedgerId(personalLedger);
  });

  Future<void> home(WidgetTester tester) =>
      openPage(tester, SettingsScreen(onLoggedOut: () {}));
  Future<void> account(WidgetTester tester) =>
      openPage(tester, AccountSecurityScreen(onLoggedOut: () {}));

  test('安不安全的判斷和網頁相同', () {
    expect(judgeSafety(0, 9), Safety.none);
    expect(judgeSafety(1, 0), Safety.risk);
    expect(judgeSafety(2, 0), Safety.noCodes);
    expect(judgeSafety(1, 2), Safety.low);
    expect(judgeSafety(1, 3), Safety.single);
    expect(judgeSafety(2, 3), Safety.good);
    expect(countryWords('TW'), '台灣');
    expect(countryWords('ZZ'), '');
    expect(countryWords('-'), '');
    expect(countryWords('IS'), 'IS', reason: '表裡沒有的寫代碼');
  });

  testWidgets('首頁每一列寫著現在的值，外觀與隱藏金額當場就改', (tester) async {
    addTearDown(() async {
      themeMode.value = ThemeMode.system;
      await setAmountsHidden(false);
    });
    await home(tester);
    for (final text in ['安全', '3 台裝置登入中', '1 份寄送中', '手機通知', '個人帳本', '紅漲綠跌']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('管理後台'), findsNothing, reason: '一般使用者看不到');
    await press(tester, '深色');
    expect(themeMode.value, ThemeMode.dark);
    await press(tester, '隱藏金額');
    expect(amountsHidden.value, isTrue);
    expect(server.writes, isEmpty);
  });

  testWidgets('首頁：不安全、只能看的帳本、管理員', (tester) async {
    server
      ..passkeys = []
      ..beAdmin(superAdmin: false);
    await ApiClient.instance.setActiveLedgerId('club', readOnly: true);
    await home(tester);
    expect(find.text('登山社'), findsOneWidget);
    expect(find.text('唯讀'), findsOneWidget);
    expect(find.text('一般管理員'), findsOneWidget);
    server.codes = {...server.codes, 'remaining': 0};
    await home(tester);
    expect(find.text('需要處理'), findsOneWidget);
    // 少讀到一樣就不寫，不猜。
    server.broken.add('/api/config');
    await home(tester);
    expect(find.text('需要處理'), findsNothing);
    expect(find.text('安全'), findsNothing);
  });

  testWidgets('新增 Passkey 先說會打開瀏覽器，回到 App 會重讀', (tester) async {
    final opened = catchLinks(tester);
    server.passkeys = [];
    await account(tester);
    expect(find.text('目前安全，但只有一種登入方式'), findsOneWidget);
    await press(tester, '現在新增 Passkey');
    expect(has('要在瀏覽器裡做'), findsOneWidget);
    expect(opened, isEmpty);
    await press(tester, '打開瀏覽器');
    expect(opened.single, endsWith('/settings/account?open=security'));

    server.passkeys = [
      {'id': 'k9', 'deviceName': 'Pixel', 'createdAt': '2026-12-24'},
    ];
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(find.text('Pixel'), findsOneWidget);
    expect(find.text('目前安全'), findsOneWidget);
  });

  testWidgets('最後一種登入方式不能刪也不能解除，沒有會被拒絕的按鈕', (tester) async {
    server.user = {...server.user, 'googleLinked': false};
    server.passkeys = [server.passkeys.first];
    await account(tester);
    await press(tester, 'iPhone');
    await press(tester, '刪除');
    expect(has('這是你唯一的登入方式'), findsOneWidget);
    expect(find.text('先不要'), findsNothing);
    await press(tester, '關閉');
    expect(server.writes, isEmpty);

    server.user = {...server.user, 'googleLinked': true};
    server.passkeys = [];
    await account(tester);
    await press(tester, '解除綁定');
    expect(has('Google 是你唯一的登入方式'), findsOneWidget);
    await press(tester, '關閉');
    expect(server.writes, isEmpty);
  });

  testWidgets('Apple 是唯一登入方式時保留綁定', (tester) async {
    server
      ..user = {...server.user, 'googleLinked': false, 'appleLinked': true}
      ..appleWebOpen = true
      ..passkeys = [];
    await account(tester);
    await press(tester, '解除綁定');
    expect(has('這是你唯一的登入方式'), findsOneWidget);
    await press(tester, '關閉');
    expect(server.writes, isEmpty);
  });

  testWidgets('解除啟用中的 Apple 須重新確認，停用中的歷史綁定可直接解除', (tester) async {
    final original = confirmIdentity;
    addTearDown(() => confirmIdentity = original);
    var checks = 0;
    confirmIdentity = (_) async {
      checks++;
      if (checks == 1) return false;
      server.staleLogin = false;
      return true;
    };
    server
      ..user = {...server.user, 'googleLinked': false, 'appleLinked': true}
      ..appleWebOpen = true
      ..staleLogin = true;
    await account(tester);
    await press(tester, '解除綁定');
    expect(checks, 1);
    expect(server.writes, isEmpty);

    await press(tester, '解除綁定');
    expect(checks, 2);
    await press(tester, '解除綁定');
    expect(server.to('POST /api/account/unlink-apple'), hasLength(1));

    server
      ..user = {...server.user, 'appleLinked': true}
      ..appleWebOpen = false
      ..staleLogin = true;
    await account(tester);
    await press(tester, '解除綁定');
    await press(tester, '解除綁定');
    expect(checks, 2);
    expect(server.to('POST /api/account/unlink-apple'), hasLength(2));
  });

  testWidgets('改 Passkey 名稱、解除 Google、登出別台裝置', (tester) async {
    await account(tester);
    await press(tester, 'Windows');
    await type(tester, '名稱', '  ');
    await press(tester, '存好名稱');
    expect(find.text('請寫一個名稱。'), findsOneWidget);
    await type(tester, '名稱', ' 公司電腦 ');
    await press(tester, '存好名稱');
    expect(server.sent('PUT /api/account/passkey/k2').single, {
      'deviceName': '公司電腦',
    });
    expect(find.text('公司電腦'), findsOneWidget);

    await press(tester, '解除綁定');
    await press(tester, '解除綁定');
    expect(server.to('DELETE /api/account/settings/google'), hasLength(1));
    expect(find.text('還沒綁定'), findsOneWidget);

    await press(tester, find.bySemanticsLabel('登出 Windows · Chrome'));
    expect(has('那台裝置馬上要重新登入'), findsOneWidget);
    await press(tester, '登出');
    expect(server.to('DELETE /api/account/sessions/s3'), hasLength(1));
    expect(find.text('已登出「Windows · Chrome」'), findsOneWidget);
    expect(find.text('2 台'), findsOneWidget);
  });

  testWidgets('沒收到回應時不說做好了，留在原地說不確定', (tester) async {
    server.lost.add('DELETE /api/account/sessions/s3');
    await account(tester);
    await press(tester, find.bySemanticsLabel('登出 Windows · Chrome'));
    await press(tester, '登出');
    expect(has('不確定有沒有改好'), findsOneWidget);
    expect(has('已登出「'), findsNothing);
    // 再按一次時已經不在了，就是上一次做好了。
    server.refused['DELETE /api/account/sessions/s3'] = (404, {'error': 'x'});
    await press(tester, '登出');
    expect(has('已登出「'), findsOneWidget);
  });

  test('時區和網頁的清單、順序、名稱相同，可以用中文或英文找', () {
    final zones = allZones('Asia/Taipei');
    expect(zones.length, greaterThan(400));
    expect(zones.toSet(), hasLength(zones.length));
    expect(zones.take(3), ['Asia/Taipei', 'Asia/Tokyo', 'Asia/Hong_Kong']);
    expect(zones[10], 'Africa/Abidjan');
    // 現在的那一個排在自己那一組的最前面，不認得的也要在裡面。
    expect(allZones('Asia/Seoul').first, 'Asia/Seoul');
    expect(allZones('Mars/Base')[10], 'Mars/Base');
    expect(zoneWords('Mars/Base'), 'Mars/Base');
    expect(searchZones(zones, '日本'), ['Asia/Tokyo']);
    expect(searchZones(zones, 'new york'), ['America/New_York']);
    expect(searchZones(zones, ' '), zones);
    expect(searchZones(zones, 'zzz'), isEmpty);
  });

  testWidgets('時區說那裡現在幾點，手機在別的時區時可以直接改過去', (tester) async {
    const channel = MethodChannel('assetpilot/zone');
    final messenger = tester.binding.defaultBinaryMessenger;
    final asked = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked.add(call.arguments);
      return {
        'local': 'Asia/Tokyo',
        if (call.arguments == 'Asia/Tokyo') 'seconds': 9 * 3600,
        if (call.arguments == 'Asia/Taipei') 'seconds': 8 * 3600,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await account(tester);
    await press(tester, '時區');
    expect(
      find.textContaining(RegExp(r'^台北標準時間現在是 \d\d:\d\d$')),
      findsOneWidget,
    );
    expect(has('這台裝置在 日本標準時間'), findsOneWidget);
    await press(tester, '改成 日本標準時間');
    expect(asked, ['Asia/Taipei', 'Asia/Tokyo']);
    expect(has('日本標準時間現在是'), findsOneWidget);
    expect(has('這台裝置在'), findsNothing);
    await press(tester, '存好');
    expect(server.sent('PATCH /api/users/me/timezone').single, {
      'timezone': 'Asia/Tokyo',
      'source': 'manual',
    });
  });

  testWidgets('時區、預設幣別、常用幣別、智慧輔助、名稱', (tester) async {
    await account(tester);
    await press(tester, '時區');
    await press(tester, '台北標準時間（Asia/Taipei）');
    await tester.enterText(find.byType(TextField).last, '日本');
    await tester.pump();
    await press(tester, 'Asia/Tokyo');
    expect(find.text('日本標準時間（Asia/Tokyo）'), findsOneWidget);
    await press(tester, '存好');
    expect(server.sent('PATCH /api/users/me/timezone').single, {
      'timezone': 'Asia/Tokyo',
      'source': 'manual',
    });
    expect(find.text('日本標準時間'), findsOneWidget);

    await press(tester, '預設幣別');
    await press(tester, find.text('台幣 TWD').last);
    await press(tester, '其他幣別');
    await type(tester, '三個字母的幣別代碼', 'th');
    await press(tester, '存好');
    expect(has('請寫三個英文字母'), findsOneWidget);
    await type(tester, '三個字母的幣別代碼', 'thb');
    await press(tester, '存好');
    expect(server.sent('PUT /api/user/settings/default-currency').single, {
      'defaultCurrency': 'THB',
    });

    await press(tester, '常用幣別');
    await press(tester, '日圓 JPY');
    await press(tester, '台幣 TWD'); // 拿不掉
    await press(tester, '存好');
    expect(server.sent('PUT /api/user/settings/pinned-currencies').single, {
      'pinnedCurrencies': ['TWD', 'USD', 'JPY'],
    });

    await press(tester, '智慧輔助');
    expect(server.smartAssist, isFalse);
    expect(find.text('智慧輔助已關閉'), findsOneWidget);
    server.lost.add('PUT /api/user/settings/smart-assist');
    await press(tester, '智慧輔助');
    expect(has('不確定有沒有改好'), findsOneWidget);
    expect(tester.widget<ApSwitch>(find.byType(ApSwitch)).value, isTrue);

    await press(tester, '顯示名稱');
    await type(tester, '顯示名稱', '阿明');
    await press(tester, '存好');
    expect(server.sent('PUT /api/account/settings/display-name').single, {
      'displayName': '阿明',
    });
    expect(find.text('阿明'), findsOneWidget);
  });

  testWidgets('刪除帳號：還擁有共用帳本時先去處理', (tester) async {
    await account(tester);
    await press(tester, '刪除我的帳號');
    expect(has('你是「我們家」的擁有者'), findsOneWidget);
    await press(tester, '去看帳本');
    expect(find.text('帳本與成員'), findsOneWidget);
    expect(server.writes, isEmpty);
  });

  testWidgets('刪除帳號：信箱一樣才能按，登入太久要重新登入', (tester) async {
    server
      ..ledgers = [server.ledgers.first]
      ..staleLogin = true;
    await account(tester);
    await press(tester, '刪除我的帳號');
    expect(enabled(tester, '永久刪除帳號'), isFalse);
    await tester.enterText(find.byType(TextField), 'other@example.com');
    await tester.pump();
    expect(enabled(tester, '永久刪除帳號'), isFalse);
    await tester.enterText(find.byType(TextField), ' Demo@Example.com ');
    await tester.pump();
    await press(tester, '永久刪除帳號');
    expect(has('要先確認是你本人'), findsOneWidget);
    expect(find.text('重新登入'), findsOneWidget);
    expect(find.text('帳號已刪除'), findsNothing);

    server.staleLogin = false;
    await press(tester, '永久刪除帳號');
    expect(server.sent('DELETE /api/account/settings/delete').last, {
      'confirmEmail': 'demo@example.com',
    });
  });

  testWidgets('登出用共用的確認', (tester) async {
    var left = false;
    await openPage(
      tester,
      AccountSecurityScreen(onLoggedOut: () => left = true),
    );
    await press(tester, find.widgetWithText(TextButton, '登出').last);
    expect(find.text('要登出嗎？'), findsOneWidget);
    await press(tester, '登出');
    expect(server.to('POST /api/auth/logout'), hasLength(1));
    expect(left, isTrue);
  });

  testWidgets('讀不到帳號時說資料都還在，可以再試', (tester) async {
    server.broken.add('/api/auth/me');
    await account(tester);
    expect(find.text('伺服器暫時沒有回應'), findsOneWidget);
    server.broken.clear();
    await press(tester, '再試一次');
    expect(find.text('目前安全'), findsOneWidget);
  });
}
