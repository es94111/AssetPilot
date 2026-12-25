// 設定類頁面：每一個能按的都夠大、讀得出名稱；一列裡有兩顆按鈕時分得開。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/admin_screen.dart';
import 'package:assetpilot/screens/categories_screen.dart';
import 'package:assetpilot/screens/ledger_screen.dart';
import 'package:assetpilot/screens/security_screens.dart';
import 'package:assetpilot/screens/settings_screen.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'steps.dart';

void main() {
  late SettingsServer server;
  setUp(() async {
    server = SettingsServer()..beAdmin();
    await server.install();
    await ApiClient.instance.setActiveLedgerId(personalLedger);
  });

  /// 由上到下讀到的每一段，能按的前面加「按」。
  List<String> read(WidgetTester tester) => [
    for (final node in tester.semantics.simulatedAccessibilityTraversal())
      [
        if (node.getSemanticsData().hasAction(SemanticsAction.tap)) '按',
        node.label.replaceAll('\n', ' '),
        node.tooltip,
      ].where((text) => text.isNotEmpty).join(' '),
  ];

  testWidgets('觸控大小與名稱', (tester) async {
    final handle = tester.ensureSemantics();
    Future<void> check(String name) async {
      await expectLater(
        tester,
        meetsGuideline(androidTapTargetGuideline),
        reason: name,
      );
      await expectLater(
        tester,
        meetsGuideline(labeledTapTargetGuideline),
        reason: name,
      );
    }

    for (final (page, steps) in <(Widget, List<String>)>[
      (SettingsScreen(onLoggedOut: () {}), []),
      (AccountSecurityScreen(onLoggedOut: () {}), []),
      (AccountSecurityScreen(onLoggedOut: () {}), ['iPhone']),
      (AccountSecurityScreen(onLoggedOut: () {}), ['常用幣別']),
      (const LedgerScreen(), []),
      (const LedgerScreen(), ['我們家']),
      (const LedgerScreen(), ['我們家', '小美']),
      (const CategoriesScreen(), []),
      (const CategoriesScreen(), ['停車費']),
      (const CategoriesScreen(), ['調整順序']),
      (const AdminScreen(canWrite: true), []),
      for (final section in ['使用者與權限', '註冊與登入', '登入紀錄', '照片', '伺服器時間'])
        (const AdminScreen(canWrite: true), [section]),
    ]) {
      await openPage(tester, page);
      for (final step in steps) {
        await press(tester, step);
      }
      await check('${page.runtimeType} $steps');
    }
    handle.dispose();
  });

  testWidgets('帳本：先讀名稱再讀切換，兩個分開按', (tester) async {
    final handle = tester.ensureSemantics();
    await openPage(tester, const LedgerScreen());
    final spoken = read(tester);
    final row = spoken.indexWhere((text) => text.contains('我們家 3 個人'));
    expect(row, greaterThan(0), reason: spoken.join('\n'));
    expect(spoken[row], startsWith('按'));
    expect(spoken[row], isNot(contains('切換')));
    expect(spoken[row + 1], '按 切換到「我們家」');
    handle.dispose();
  });

  testWidgets('安全摘要在最前面，裝置的登出說得出是哪一台', (tester) async {
    final handle = tester.ensureSemantics();
    await openPage(tester, AccountSecurityScreen(onLoggedOut: () {}));
    final spoken = read(tester);
    int at(String text) => spoken.indexWhere((line) => line.contains(text));
    final order = [
      '目前安全',
      '用其中一種就能登入',
      '還有 9 組',
      '登出 Windows',
      '顯示名稱',
      '刪除我的帳號',
    ];
    final places = order.map(at).toList();
    expect(places, everyElement(greaterThanOrEqualTo(0)), reason: '$spoken');
    expect(places, [...places]..sort());
    handle.dispose();
  });
}
