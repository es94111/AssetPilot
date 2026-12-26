// 設定首頁、帳號與安全的圖。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/platform/platform_info.dart';
import 'package:assetpilot/platform/push_service.dart';
import 'package:assetpilot/screens/security_screens.dart';
import 'package:assetpilot/screens/settings/phone_notifications_screen.dart';
import 'package:assetpilot/screens/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../reports/report_shell.dart';
import 'fake_phone.dart';
import 'settings_fixture.dart';

/// 看得完整頁的手機。
const tallIos = Device('full', TargetPlatform.iOS, Size(393, 2600), 59, 34);
const tallNarrow = Device(
  'w360-full',
  TargetPlatform.android,
  Size(360, 6400),
  32,
  24,
);
const tallPad = Device(
  'pad-wide-full',
  TargetPlatform.iOS,
  Size(1112, 1700),
  24,
  20,
);

/// 每一頁都要看的樣子。
const looks = [
  (tallIos, Brightness.light, 1.0),
  (tallIos, Brightness.dark, 1.0),
  (Device.android, Brightness.light, 1.0),
  (Device.narrow, Brightness.light, 1.0),
  (big430, Brightness.dark, 1.0),
  (Device.tablet, Brightness.light, 1.0),
  (tallPad, Brightness.light, 1.0),
  (phoneWide, Brightness.light, 1.0),
  (tallNarrow, Brightness.light, 2.0),
];

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 400));
  }
}

/// 連不上時 `ApiClient` 會隔幾秒自己再試，等它試完。
Future<void> settleOffline(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
}

Future<void> tapText(WidgetTester tester, String text) async {
  final target = find.text(text).last;
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await settle(tester);
}

Future<void> draw(
  WidgetTester tester,
  String name,
  Widget Function() page,
  Iterable<(Device, Brightness, double)> looks, {
  Future<void> Function()? act,
}) async {
  await tester.runAsync(loadSystemFont);
  for (final (device, look, scale) in looks) {
    await shoot(
      tester,
      name,
      device,
      PageShell(KeyedSubtree(key: UniqueKey(), child: page())),
      brightness: look,
      textScale: scale,
      act: () async {
        await settle(tester);
        await act?.call();
      },
    );
  }
}

void main() {
  late SettingsServer server;
  setUp(() async {
    server = SettingsServer();
    await server.install();
    await ApiClient.instance.setActiveLedgerId(personalLedger);
  });

  SettingsScreen home() => SettingsScreen(onLoggedOut: () {});
  AccountSecurityScreen account() => AccountSecurityScreen(onLoggedOut: () {});

  testWidgets('設定首頁', (tester) async {
    server.beAdmin();
    await draw(tester, 'home', home, looks);
  });

  testWidgets('設定首頁：一般使用者、只能看的帳本、不安全、離線', (tester) async {
    server
      ..passkeys = []
      ..codes = {
        'generated': false,
        'remaining': 0,
        'total': 0,
        'createdAt': null,
      }
      ..ledgers[2]['name'] = '二〇二六年中央山脈南二段縱走與後勤支援小隊公積金';
    await ApiClient.instance.setActiveLedgerId('club', readOnly: true);
    await draw(tester, 'home-risk', home, looks.take(1));
    await draw(tester, 'home-risk', home, [
      (Device.narrow, Brightness.light, 1.0),
    ]);
    server.down = true;
    await draw(
      tester,
      'home-offline',
      home,
      looks.take(1),
      act: () => settleOffline(tester),
    );
  });

  testWidgets('帳號與安全', (tester) async {
    await draw(tester, 'account', account, looks);
  });

  testWidgets('帳號與安全：各種情況', (tester) async {
    server
      ..passkeys = []
      ..codes = {
        'generated': true,
        'remaining': 0,
        'total': 10,
        'createdAt': 1000,
      };
    await draw(tester, 'account-risk', account, looks.take(1));
    server.googleOpen = false;
    await draw(tester, 'account-none', account, looks.take(1));
    server.broken.addAll([
      '/api/account/passkeys',
      '/api/account/recovery-codes',
      '/api/account/sessions',
      '/api/user/login-audit',
      '/api/user/settings/smart-assist',
      '/api/users/me',
    ]);
    await draw(tester, 'account-partly', account, looks.take(1));
    server.broken.add('/api/auth/me');
    await draw(tester, 'account-broken', account, [
      (Device.iphone, Brightness.light, 1.0),
    ]);
  });

  testWidgets('帳號與安全：面板與確認', (tester) async {
    const phone = [
      (Device.iphone, Brightness.light, 1.0),
      (Device.android, Brightness.dark, 1.0),
    ];
    for (final (name, steps) in [
      ('unlink', ['解除綁定']),
      ('passkey', ['iPhone']),
      ('add-passkey', ['新增 Passkey']),
      ('session', ['登出這一台']),
      ('name', ['顯示名稱']),
      ('zone', ['時區']),
      ('currency', ['預設幣別']),
      ('pinned', ['常用幣別']),
      ('delete', ['刪除我的帳號']),
    ]) {
      await draw(
        tester,
        'sheet-$name',
        account,
        phone,
        act: () async {
          for (final step in steps) {
            if (step == '登出這一台') {
              final button = find.bySemanticsLabel('登出 Windows · Chrome');
              await tester.scrollUntilVisible(
                button,
                300,
                scrollable: find.byType(Scrollable).first,
              );
              await tester.tap(button);
              await settle(tester);
              continue;
            }
            await tester.scrollUntilVisible(
              find.text(step),
              300,
              scrollable: find.byType(Scrollable).first,
            );
            await tapText(tester, step);
          }
        },
      );
    }
    server
      ..staleLogin = true
      ..ledgers = server.ledgers.where((l) => l['id'] != 'home').toList();
    await draw(
      tester,
      'sheet-delete-stale',
      account,
      [
        (Device.iphone, Brightness.light, 1.0),
        (Device.narrow, Brightness.light, 2.0),
      ],
      act: () async {
        await tester.scrollUntilVisible(
          find.text('刪除我的帳號'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tapText(tester, '刪除我的帳號');
        await tester.enterText(find.byType(TextField), 'demo@example.com');
        await tester.pump();
        await tapText(tester, '永久刪除帳號');
      },
    );
  });

  testWidgets('手機通知：裝置清單、確認與各種情況', (tester) async {
    PhoneNotificationsScreen page() => const PhoneNotificationsScreen();
    PlatformInfo.override = AppPlatform.android;
    addTearDown(() => PlatformInfo.override = null);
    FakePhone(tester.binding);
    await PushService.instance.turnOn('u1');
    server.browsers = pushBrowsers();
    await draw(tester, 'push', page, looks);
    Future<void> scrollTo(Finder target) => tester.scrollUntilVisible(
      target,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    final sizes = [looks.first, looks.last];
    for (final (name, take) in [
      ('phone', 'AssetPilot App（Android）'),
      ('browser', 'Windows · Chrome'),
    ]) {
      await draw(
        tester,
        'push-remove-$name',
        page,
        sizes,
        act: () async {
          final button = find.bySemanticsLabel('拿掉 $take');
          await scrollTo(button);
          await tester.tap(button);
          await settle(tester);
        },
      );
    }
    await draw(
      tester,
      'push-tested',
      page,
      sizes,
      act: () async {
        await scrollTo(find.text('傳送測試通知到瀏覽器'));
        await tapText(tester, '傳送測試通知到瀏覽器');
      },
    );
    server.browsers = [
      for (var i = 0; i < 20; i++)
        pushBrowser(
          'b$i',
          'Mozilla/5.0 (Linux; Android 14) SamsungBrowser/27.0 Chrome/125',
          Duration(days: i + 1),
        ),
    ];
    await draw(tester, 'push-many', page, looks.take(1));
    server.admin['push'] = {'enabled': false, 'publicKey': ''};
    await draw(tester, 'push-closed', page, looks.take(1));
    server
      ..pushPhone = null
      ..admin['push'] = {'enabled': true, 'publicKey': 'x'}
      ..browsers = [];
    await draw(tester, 'push-none', page, looks.take(1));
    server.broken.add('/api/push/subscriptions');
    await draw(tester, 'push-unread', page, looks.take(1));
    server.broken.clear();
    server.refused['GET /api/push/subscriptions'] = (404, {'error': 'x'});
    await draw(tester, 'push-old', page, looks.take(1));
  });
}
