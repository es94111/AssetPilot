// 登入紀錄與操作紀錄的圖。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'package:assetpilot/screens/admin/audit_section.dart';
import 'package:assetpilot/screens/admin/logins_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../reports/report_shell.dart';
import '../settings_shots_test.dart' show draw, settleOffline, tapText;
import 'security_fixture.dart' hide settle;

const _looks = [
  (Device.iphone, Brightness.light, 1.0),
  (Device.android, Brightness.dark, 1.0),
  (Device.narrow, Brightness.light, 2.0),
  (Device.tablet, Brightness.light, 1.0),
  (phoneWide, Brightness.light, 1.0),
];

void main() {
  late SecurityServer server;
  setUp(() async {
    server = SecurityServer()
      ..logins = [
        for (var i = 0; i < 70; i++)
          adminLogin(i, ok: i % 4 != 1, reason: 'credential_not_found'),
      ]
      ..audit = [
        auditLog(0, 'admin.keyring_rotation.settings_update'),
        auditLog(1, 'download_backup'),
        auditLog(2, 'restore_backup', result: 'rolled_back'),
        auditLog(3, 'mcp_create_credit_card_repayment', user: 'u2'),
        auditLog(4, 'api_token_create', result: 'failed', user: 'u3'),
        auditLog(5, 'keyring.rotation.completed', user: ''),
        for (var i = 6; i < 130; i++)
          auditLog(i, i.isEven ? 'admin.user.role_change' : 'export_reports'),
      ];
    await server.install();
  });

  Future<void> scrollTo(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(
      target,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> openFailed(WidgetTester tester) async {
    await scrollTo(tester, find.byKey(const ValueKey('login-la_1')));
    await tapText(tester, '沒有對應的帳號');
  }

  testWidgets('登入紀錄', (tester) async {
    Widget page() => const LoginsSection(canWrite: true);
    await draw(tester, 'logins', page, _looks);
    await draw(
      tester,
      'logins-pick',
      page,
      _looks,
      act: () async {
        await tapText(tester, '選取');
        for (final id in ['login-la_0', 'login-la_1']) {
          final row = find.byKey(ValueKey(id));
          await scrollTo(tester, row);
          await tester.tap(row, warnIfMissed: false);
          await tester.pump(const Duration(milliseconds: 300));
        }
      },
    );
    await draw(
      tester,
      'logins-filter',
      page,
      _looks.take(3),
      act: () => tapText(tester, '篩選'),
    );
    await draw(
      tester,
      'logins-detail',
      page,
      _looks.take(3),
      act: () => openFailed(tester),
    );
    await draw(
      tester,
      'logins-delete',
      page,
      _looks.take(3),
      act: () async {
        await openFailed(tester);
        await tapText(tester, '刪除這筆紀錄');
      },
    );
    await draw(
      tester,
      'logins-viewer',
      () => const LoginsSection(canWrite: false),
      _looks.take(1),
    );
    server.logins = [];
    await draw(tester, 'logins-none', page, _looks.take(1));
    server.down = true;
    await draw(
      tester,
      'logins-offline',
      page,
      _looks.take(1),
      act: () => settleOffline(tester),
    );
  });

  testWidgets('操作紀錄', (tester) async {
    Widget page() => const AuditSection(canWrite: true);
    await draw(tester, 'audit', page, _looks);
    await draw(
      tester,
      'audit-end',
      page,
      _looks.take(3),
      act: () => scrollTo(tester, find.text('保留多久')),
    );
    await draw(
      tester,
      'audit-detail',
      page,
      _looks.take(2),
      act: () => tapText(tester, '改金鑰輪替設定'),
    );
    await draw(
      tester,
      'audit-purge',
      page,
      _looks.take(3),
      act: () async {
        await scrollTo(tester, find.widgetWithText(TextButton, '清除過期的紀錄'));
        await tapText(tester, '清除過期的紀錄');
      },
    );
    await draw(
      tester,
      'audit-viewer',
      () => const AuditSection(canWrite: false),
      _looks.take(1),
    );
  });
}
