// 首頁的操作：編輯版面、復原、有改動時重讀。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/home_preferences.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/ledger_changes.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/home/home_editor.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fixture.dart';

void main() {
  late FakeHomeServer server;

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: DashboardScreen(preferenceUserId: 'demo'),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  // 大數字和「NT$」寫在同一段文字裡。
  Finder amount(String digits) =>
      find.textContaining(digits, findRichText: true);

  setUp(() async {
    server = FakeHomeServer()..install();
    await ApiClient.instance.setActiveLedgerId('personal:test');
  });

  double top(WidgetTester tester, String title) =>
      tester.getTopLeft(find.text(title)).dy;

  testWidgets('編輯首頁：換順序、關掉一塊、儲存後可以復原', (tester) async {
    tester.view
      ..physicalSize = const Size(400, 2600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester);
    final recent = trKey('uiAppHomeRecent');
    final spending = trKey('uiAppHomeSpending');
    final heatmap = trKey('uiAppHomeHeatmap');
    expect(top(tester, recent), lessThan(top(tester, spending)));

    await tap(tester, find.text(trKey('uiAppHomeEdit')));
    expect(find.byType(HomeEditor), findsOneWidget);
    await tap(
      tester,
      find.byTooltip(trKey('uiAppHomeEditUp', {'name': spending})),
    );
    await tap(
      tester,
      find.byWidgetPredicate(
        (widget) =>
            widget is ApSwitch &&
            widget.label == trKey('uiAppHomeEditShow', {'name': heatmap}),
      ),
    );
    await tap(tester, find.text(trKey('commonSave')));

    expect(find.byType(HomeEditor), findsNothing);
    expect(top(tester, spending), lessThan(top(tester, recent)));
    expect(find.text(heatmap), findsNothing);
    expect(server.to('/api/user/settings/home', 'PUT'), hasLength(1));

    await tester.tap(find.text(trKey('uiAppUndo')));
    await tester.pumpAndSettle();
    expect(top(tester, recent), lessThan(top(tester, spending)));
    expect(find.text(heatmap), findsOneWidget);
    expect(server.to('/api/user/settings/home', 'PUT'), hasLength(2));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('編輯首頁：改了還沒存就離開會先問，沒改就直接離開', (tester) async {
    tester.view
      ..physicalSize = const Size(400, 2600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester);
    final close = find.byIcon(ApIcons.x);
    await tap(tester, find.text(trKey('uiAppHomeEdit')));
    await tap(tester, close);
    expect(find.byType(HomeEditor), findsNothing);

    await tap(tester, find.text(trKey('uiAppHomeEdit')));
    await tap(
      tester,
      find.byTooltip(
        trKey('uiAppHomeEditUp', {'name': trKey('uiAppHomeSpending')}),
      ),
    );
    await tap(tester, close);
    expect(find.text(trKey('uiAddDiscardTitle')), findsOneWidget);
    await tap(tester, find.text(trKey('uiAddKeepEditing')));
    expect(find.byType(HomeEditor), findsOneWidget);
    await tester.binding.handlePopRoute(); // 系統的返回也一樣
    await tester.pumpAndSettle();
    await tap(tester, find.text(trKey('uiAddDiscard')));
    expect(find.byType(HomeEditor), findsNothing);
    expect(server.to('/api/user/settings/home', 'PUT'), isEmpty);
  });

  testWidgets('編輯首頁：沒改不能儲存，恢復預設', (tester) async {
    server.home['layout'] = {
      'order': homeModuleIds.reversed.toList(),
      'hidden': <String>[],
    };
    tester.view
      ..physicalSize = const Size(400, 3200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester);
    await tap(tester, find.text(trKey('uiAppHomeEdit')));
    await tap(tester, find.text(trKey('commonSave')));
    expect(find.byType(HomeEditor), findsOneWidget, reason: '沒有改動');
    await tap(tester, find.text(trKey('uiAppHomeEditReset')));
    await tap(tester, find.text(trKey('commonSave')));
    expect(find.byType(HomeEditor), findsNothing);
    expect(find.text(trKey('uiAppHomeGoals')), findsNothing);
    expect(
      (await const HomePreferenceStore().loadHomeLayout(userId: 'demo'))!
          .layout,
      HomeLayoutPreference.defaults(),
    );
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('編輯首頁：現成的組合、移到最上面、提醒有持股的人', (tester) async {
    tester.view
      ..physicalSize = const Size(400, 2600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester);
    await tap(tester, find.text(trKey('uiAppHomeEdit')));
    expect(find.text('你有持股，打開就能看到市值和損益'), findsOneWidget);
    await tap(tester, find.text('看資產'));
    expect(find.text('你有持股，打開就能看到市值和損益'), findsNothing);
    await tap(tester, find.byTooltip('把最近交易移到最上面'));
    await tap(tester, find.text(trKey('commonSave')));
    expect(find.text(trKey('uiHomeEditSaved')), findsOneWidget);
    expect(top(tester, '最近交易'), lessThan(top(tester, '持股')));
    expect(find.text('花在哪裡'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('新增、刪除或還原交易後，首頁會重讀', (tester) async {
    await open(tester);
    expect(amount('8,563'), findsWidgets);
    server.home
      ..['expense'] = 35337
      ..['daily'][23] = 406
      ..['budget'] = {
        'total': 45000,
        'fixedLeft': 1200,
        'left': 8463,
        'perDay': 1057,
      };
    ledgerChanges.value++;
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(amount('8,463'), findsWidgets);
    expect(amount('8,563'), findsNothing);
  });
}
