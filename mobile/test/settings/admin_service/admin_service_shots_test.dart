// 後台服務設定的圖。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'dart:async';

import 'package:assetpilot/screens/admin/ai_section.dart';
import 'package:assetpilot/screens/admin/email_section.dart';
import 'package:assetpilot/screens/admin/push_section.dart';
import 'package:assetpilot/screens/admin/reports_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../reports/report_shell.dart';
import '../settings_shots_test.dart'
    show draw, looks, settle, settleOffline, tallIos, tallNarrow, tapText;
import 'service_fixture.dart';

const _pages = [
  (tallIos, Brightness.light, 1.0),
  (Device.android, Brightness.dark, 1.0),
  (Device.tablet, Brightness.light, 1.0),
  (tallNarrow, Brightness.light, 2.0),
];
const _one = [(tallIos, Brightness.light, 1.0)];
const _sheets = [
  (Device.iphone, Brightness.light, 1.0),
  (Device.android, Brightness.dark, 1.0),
  (tallNarrow, Brightness.light, 2.0),
];

void main() {
  late ServiceServer server;
  setUp(() async {
    server = ServiceServer()..beAdmin();
    await server.install();
  });

  Future<void> steps(WidgetTester tester, List<Object> steps) async {
    for (final step in steps) {
      if (step is Finder) {
        await tester.tap(step);
        await settle(tester);
      } else {
        await tapText(tester, '$step');
      }
    }
  }

  final pages = <String, Widget Function(bool canWrite)>{
    'email': (canWrite) => EmailSection(canWrite: canWrite),
    'push': (canWrite) => PushSection(canWrite: canWrite),
    'reports': (canWrite) => ReportsSection(canWrite: canWrite),
    'ai': (canWrite) => AiSection(canWrite: canWrite),
  };

  testWidgets('四個頁面、只能看、離線', (tester) async {
    for (final MapEntry(key: name, value: page) in pages.entries) {
      server.beAdmin();
      await draw(tester, name, () => page(true), _pages);
      server.beAdmin(superAdmin: false);
      await draw(tester, '$name-viewer', () => page(false), _one);
    }
    server.down = true;
    await draw(
      tester,
      'reports-offline',
      () => pages['reports']!(true),
      _one,
      act: () => settleOffline(tester),
    );
  });

  testWidgets('還沒設定、展開說明、沒有排程', (tester) async {
    server
      ..admin['email-providers'] = {'primary': '', 'fallback': ''}
      ..admin['push'] = {'enabled': false, 'publicKey': ''}
      ..android = false
      ..reports = []
      ..ai = {
        'endpoint': '',
        'model': '',
        'enabled': false,
        'version': 1,
        'hasApiKey': false,
        'canStoreKey': false,
      };
    for (final name in ['email', 'push', 'ai']) {
      await draw(tester, '$name-unset', () => pages[name]!(true), [
        _pages.first,
        _pages.last,
      ], act: () => steps(tester, ['怎麼設定']));
    }
    await draw(
      tester,
      'reports-empty',
      () => pages['reports']!(true),
      looks.take(2),
    );
  });

  testWidgets('面板與確認', (tester) async {
    Future<void> show(String name, String page, List<Object> list) => draw(
      tester,
      'sheet-$name',
      () => pages[page]!(true),
      _sheets,
      act: () => steps(tester, list),
    );
    await show('mail-ask', 'email', ['寄一封測試信給我']);
    await show('report', 'reports', ['demo@example.com']);
    await show('report-failed', 'reports', ['mei@example.com']);
    await show('report-send', 'reports', ['demo@example.com', '馬上寄']);
    await show('report-delete', 'reports', ['demo@example.com', '刪除']);
    await show('report-add', 'reports', [find.byTooltip('新增報表寄送')]);
    await show('report-add-monthly', 'reports', [
      find.byTooltip('新增報表寄送'),
      '每月',
    ]);
  });

  testWidgets('寄好、不確定、別人先改過', (tester) async {
    await draw(
      tester,
      'email-sent',
      () => pages['email']!(true),
      _one,
      act: () => steps(tester, ['寄一封測試信給我', '寄出']),
    );
    server.lost.add('POST $mailPath');
    await draw(
      tester,
      'email-unsure',
      () => pages['email']!(true),
      _one,
      act: () => steps(tester, ['寄一封測試信給我', '寄出']),
    );
    server.hold = Completer();
    await draw(
      tester,
      'reports-sending',
      () => pages['reports']!(true),
      _one,
      act: () => steps(tester, ['demo@example.com', '馬上寄', '寄出']),
    );
    server.hold!.complete();
    server.hold = null;
    await settle(tester);
    await draw(
      tester,
      'ai-clash',
      () => pages['ai']!(true),
      [_pages.first, _pages.last],
      act: () async {
        await tester.enterText(find.byType(TextField).at(1), 'my-model');
        server.ai = {
          ...server.ai,
          'version': (server.ai['version'] as int) + 1,
          'model': 'their-model',
        };
        await steps(tester, ['存好修改']);
      },
    );
  });
}
