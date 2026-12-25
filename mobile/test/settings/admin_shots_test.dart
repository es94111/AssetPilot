// 管理後台的圖。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'package:assetpilot/screens/admin_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../reports/report_shell.dart';
import 'admin_replies.dart';
import 'settings_fixture.dart';
import 'settings_shots_test.dart'
    show draw, looks, settle, settleOffline, tallIos, tallNarrow, tapText;

const _pages = [
  (tallIos, Brightness.light, 1.0),
  (Device.android, Brightness.dark, 1.0),
  (tallNarrow, Brightness.light, 2.0),
];

void main() {
  late SettingsServer server;
  setUp(() async {
    server = SettingsServer()..beAdmin();
    await server.install();
  });

  Widget page([bool canWrite = true]) => AdminScreen(canWrite: canWrite);

  testWidgets('後台首頁', (tester) async {
    await draw(tester, 'admin', page, looks);
  });

  testWidgets('後台首頁：有事、只能看、沒讀到、離線', (tester) async {
    server.admin
      ..['email-providers'] = {'primary': '', 'fallback': ''}
      ..['push'] = {'enabled': false}
      ..['certs'] = {
        'originCert': {'validTo': 'Jan  5 00:00:00 2027 GMT'},
        'originKeyExists': true,
        'originCa': null,
      }
      ..['login-audit'] = {
        'scope': 'all',
        'logs': [
          for (var i = 0; i < 7; i++)
            adminLogin(i, ok: false, reason: 'verification_failed'),
        ],
      };
    await draw(tester, 'admin-todo', page, [looks[0], looks[1], looks[6]]);
    server.beAdmin(superAdmin: false);
    await draw(tester, 'admin-viewer', () => page(false), looks.take(1));
    server.admin = adminReplies();
    server.broken.add('/api/admin/certs');
    await draw(tester, 'admin-partly', () => page(false), looks.take(1));
    server.down = true;
    await draw(
      tester,
      'admin-offline',
      page,
      looks.take(1),
      act: () => settleOffline(tester),
    );
  });

  testWidgets('每一區', (tester) async {
    server.admin['users'] = [
      ...server.admin['users'] as List,
      for (var i = 0; i < 60; i++)
        adminUser('m$i', 'member$i@example.com', '成員 $i'),
    ];
    server.admin['login-audit'] = {
      'scope': 'all',
      'logs': [
        for (var i = 0; i < 70; i++)
          adminLogin(i, ok: i % 4 != 1, reason: 'credential_not_found'),
      ],
    };
    for (final (id, name) in [
      ('users', '使用者與權限'),
      ('signup', '註冊與登入'),
      ('logins', '登入紀錄'),
      ('stocks', '股價更新'),
      ('photos', '照片'),
      ('audit', '操作紀錄'),
      ('time', '伺服器時間'),
    ]) {
      Future<void> open() async {
        await tester.scrollUntilVisible(
          find.text(name),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tapText(tester, name);
      }

      await draw(tester, 'admin-$id', page, _pages, act: open);
      server.beAdmin(superAdmin: false);
      await draw(
        tester,
        'admin-$id-viewer',
        () => page(false),
        _pages.take(1),
        act: open,
      );
      server.beAdmin();
    }
  });

  testWidgets('面板與確認', (tester) async {
    Future<void> show(String name, List<String> steps) => draw(
      tester,
      'sheet-$name',
      page,
      [
        (Device.iphone, Brightness.light, 1.0),
        (Device.android, Brightness.dark, 1.0),
      ],
      act: () async {
        for (final step in steps) {
          if (find.text(step).evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              find.text(step),
              250,
              scrollable: find.byType(Scrollable).last,
            );
          }
          await tapText(tester, step);
        }
      },
    );
    await show('user', ['使用者與權限', 'grandpa@example.com']);
    await show('user-role', ['使用者與權限', 'grandpa@example.com', '改成超級管理員']);
    await show('user-delete', ['使用者與權限', 'grandpa@example.com', '刪除這個使用者']);
    await show('stocks-done', ['股價更新', '現在更新']);
    await draw(
      tester,
      'sheet-lock',
      page,
      [(Device.iphone, Brightness.light, 1.0)],
      act: () async {
        await tapText(tester, '註冊與登入');
        final field = find.widgetWithText(TextField, '').last;
        await tester.ensureVisible(field);
        await tester.enterText(field, '198.51.100.1');
        await settle(tester);
        await tapText(tester, '存好修改');
      },
    );
  });
}
