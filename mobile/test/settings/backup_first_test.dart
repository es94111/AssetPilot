// 刪除以前先留一份：App 的每一頁都在分頁自己的導覽裡，確認視窗在最外層，
// 打開的頁面要在視窗上面，回來時視窗還在。
import 'package:assetpilot/screens/admin/users_section.dart';
import 'package:assetpilot/screens/ledger_screen.dart';
import 'package:assetpilot/screens/security_screens.dart';
import 'package:assetpilot/screens/transfer/transfer_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'steps.dart';

void main() {
  late SettingsServer server;
  setUp(() async {
    server = SettingsServer();
    await server.install();
  });

  Future<void> check(
    WidgetTester tester,
    Widget page, {
    required List<String> steps,
    required String link,
    required String title,
  }) async {
    await openPage(
      tester,
      Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => page),
      ),
    );
    for (final step in steps) {
      await press(tester, step);
    }
    expect(find.text(title), findsOneWidget);
    await press(tester, link);
    expect(find.byType(TransferScreen).hitTestable(), findsOneWidget);
    await press(tester, find.byTooltip('返回').hitTestable());
    expect(find.byType(TransferScreen), findsNothing);
    expect(find.text(title).hitTestable(), findsOneWidget);
    expect(server.writes, isEmpty);
  }

  testWidgets('刪除帳號', (tester) async {
    server.ledgers = [server.ledgers.first];
    await check(
      tester,
      AccountSecurityScreen(onLoggedOut: () {}),
      steps: ['刪除我的帳號'],
      link: '先下載備份',
      title: '刪除我的帳號？',
    );
  });

  testWidgets('刪除共用帳本', (tester) async {
    server.members['home'] = [server.members['home']!.first];
    await check(
      tester,
      const LedgerScreen(),
      steps: ['我們家', '刪除帳本'],
      link: '先匯出一份',
      title: '刪除「我們家」？',
    );
  });

  testWidgets('刪除使用者', (tester) async {
    server.beAdmin();
    await check(
      tester,
      const UsersSection(canWrite: true),
      steps: ['grandpa@example.com', '刪除這個使用者'],
      link: '到匯入匯出',
      title: '刪除這個使用者？',
    );
  });
}
