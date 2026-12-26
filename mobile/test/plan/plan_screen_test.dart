// 規劃三頁的操作：和首頁同一個數字、改預算、刪除與復原、檢視者、隱藏金額、
// 表單存檔的說明。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/home_preferences.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/plan/budget_fixed.dart';
import 'package:assetpilot/screens/plan/budget_rows.dart';
import 'package:assetpilot/screens/plan/plan_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fixture.dart';

void main() {
  late PlanServer server;

  setUp(() async {
    server = PlanServer()..start();
    await ApiClient.instance.setActiveLedgerId('personal:test');
  });

  Future<void> open(WidgetTester tester, Widget home) async {
    tester.view
      ..physicalSize = const Size(400, 2600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildAssetPilotTheme(Brightness.light), home: home),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openTab(WidgetTester tester, PlanTab tab) =>
      open(tester, PlanScreen(tab: tab));

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Finder label(String key, [Json vars = const {}]) =>
      find.text(trKey(key, vars));
  // 分頁的字疊了一份粗體的，選到時寬度才不會變。
  Finder tab(PlanTab tab) => find
      .descendant(
        of: find.byType(ApTabs),
        matching: find.text(trKey(tab.label)),
      )
      .last;
  Finder says(String text) => find.textContaining(text, findRichText: true);
  Finder keyed(String key) => find.byKey(ValueKey(key));

  /// 提示和重讀的計時器都跑完。
  Future<void> settle(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 12));

  Future<void> type(WidgetTester tester, String digits) async {
    for (final digit in digits.split('')) {
      await tester.tap(find.widgetWithText(InkWell, digit).last);
      await tester.pump();
    }
  }

  Json row(List<Json> rows, String id) => rows.firstWhere((r) => r['id'] == id);

  /// 這個月的首頁內容讀了幾次，不算為了參考過去金額讀的月份。
  int reads() => server.to('/api/home').where((r) => !r.url.hasQuery).length;
  List<Json> december() => server.budgets['2026-12']!;

  // ── 三頁共用 ───────────────────────────────────────────────

  testWidgets('還能花的數字和首頁一樣', (tester) async {
    await open(tester, DashboardScreen(preferenceUserId: 'demo'));
    expect(says('8,563'), findsWidgets);
    await openTab(tester, PlanTab.budget);
    expect(says('8,563'), findsOneWidget);
    expect(says('已花 35,237'), findsOneWidget);
    await settle(tester);
  });

  testWidgets('首頁的目標打開 App 的目標頁，不開網頁', (tester) async {
    server.home['layout'] = {'order': homeModuleIds, 'hidden': <String>[]};
    await open(tester, DashboardScreen(preferenceUserId: 'demo'));
    final all = find.bySemanticsLabel(
      '${trKey('uiAppHomeGoals')}，${trKey('uiHomeGoalsLink')}',
    );
    await tap(tester, all);
    expect(find.byType(PlanScreen), findsOneWidget);
    expect(find.text('換車頭期款'), findsOneWidget);
    await settle(tester);
  });

  testWidgets('分頁之間互相到得了，看過的不重讀', (tester) async {
    await openTab(tester, PlanTab.budget);
    await tap(
      tester,
      find.descendant(
        of: find.byType(BudgetFixedCard),
        matching: label('uiShellTabsRecurring'),
      ),
    );
    expect(label('uiAppPlanMonthlyFixed'), findsOneWidget);
    await tap(tester, tab(PlanTab.goals));
    expect(find.text('換車頭期款'), findsOneWidget);
    await tap(tester, tab(PlanTab.budget));
    expect(says('8,563'), findsOneWidget);
    expect(reads(), 1);
    await settle(tester);
  });

  testWidgets('固定收支有不計入統計的，說每月平均沒有算進來', (tester) async {
    row(server.rules, 'r1')['excludeFromStats'] = true;
    await openTab(tester, PlanTab.recurring);
    expect(says('有 1 筆不計入統計，沒有算進來。'), findsOneWidget);
    await settle(tester);
  });

  testWidgets('檢視者只能看，三頁都沒有新增、調整和刪除', (tester) async {
    await ApiClient.instance.setActiveLedgerId('family', readOnly: true);
    await openTab(tester, PlanTab.budget);
    expect(label('uiAppPlanAdjust'), findsNothing);
    expect(label('uiAppPlanAdjustAll', {'month': 12}), findsNothing);
    expect(label('uiAppPlanAddCategory'), findsNothing);
    expect(
      find.byTooltip(trKey('uiAppPlanSetFor', {'name': '其他'})),
      findsNothing,
    );
    await tap(tester, find.text('餐飲'));
    expect(label('uiAppPlanSeeTransactions'), findsOneWidget);
    expect(label('uiAppPlanDeleteThis'), findsNothing);
    await tap(tester, find.byTooltip(trKey('commonClose')));

    await tap(tester, tab(PlanTab.recurring));
    expect(keyed('plan-add'), findsNothing);
    expect(label('uiAppPlanFix'), findsNothing);
    expect(label('uiAppPlanResume'), findsNothing);
    await tap(tester, keyed('recurring-r2'));
    expect(label('commonEdit'), findsNothing);
    expect(label('commonDelete'), findsNothing);
    await tap(tester, find.byTooltip(trKey('commonClose')));

    await tap(tester, tab(PlanTab.goals));
    expect(label('uiAppPlanAddGoal'), findsNothing);
    expect(label('uiAppPlanAddLoan'), findsNothing);
    await tap(tester, find.text('換車頭期款'));
    expect(find.byTooltip(trKey('commonEdit')), findsNothing);
    expect(find.byTooltip(trKey('commonDelete')), findsNothing);
    await settle(tester);
  });

  testWidgets('隱藏金額時，三頁看不到也聽不到金額', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.runAsync(() => setAmountsHidden(true));
    await openTab(tester, PlanTab.budget);
    // 百分比、天數、筆數可以留著，四位數以上的一定是金額。
    final amount = RegExp(r'\d,\d{3}|\d{5,}');
    void check(String where) {
      final found = <String>[];
      void visit(SemanticsNode node) {
        final data = node.getSemanticsData();
        found.addAll([data.label, data.value, data.hint, data.tooltip]);
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      final view = tester.binding.renderViews.first;
      visit(view.owner!.semanticsOwner!.rootSemanticsNode!);
      expect(found.where((text) => text.contains('已隱藏')), isNotEmpty);
      for (final text in tester.widgetList<RichText>(find.byType(RichText))) {
        found.add(text.text.toPlainText());
      }
      expect(found.where(amount.hasMatch), isEmpty, reason: where);
    }

    check('預算');
    await tap(tester, find.text('餐飲'));
    check('預算的一個分類');
    await tap(tester, find.byTooltip(trKey('commonClose')));
    await tap(tester, tab(PlanTab.recurring));
    check('固定收支');
    await tap(tester, keyed('recurring-r4'));
    check('一筆固定收支');
    await tap(tester, find.byTooltip(trKey('commonClose')));
    await tap(tester, tab(PlanTab.goals));
    check('目標');
    await tap(tester, find.text('車貸'));
    check('貸款');
    await settle(tester);
    handle.dispose();
  });

  for (final tab in PlanTab.values) {
    testWidgets('${tab.name} 按得到的地方夠大，也都有名稱', (tester) async {
      final handle = tester.ensureSemantics();
      await openTab(tester, tab);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await settle(tester);
      handle.dispose();
    });
  }

  testWidgets('重讀失敗時留著上次的內容，並說不是最新的', (tester) async {
    await openTab(tester, PlanTab.goals);
    server.broken.add('/api/goals');
    await tester.fling(find.text('換車頭期款'), const Offset(0, 500), 1500);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('換車頭期款'), findsOneWidget);
    expect(label('uiAppRetry'), findsOneWidget);
    server.broken.clear();
    await tap(tester, label('uiAppRetry'));
    expect(label('uiAppRetry'), findsNothing);
    await settle(tester);
  });

  // ── 預算 ───────────────────────────────────────────────────

  testWidgets('超出的分類直接調整，存好後只重讀一次', (tester) async {
    await openTab(tester, PlanTab.budget);
    expect(says('超出 194'), findsOneWidget);
    await tap(tester, label('uiAppPlanAdjust').last);
    await type(tester, '9500');
    await tester.tap(label('uiAddSaveEdit'));
    await tester.pumpAndSettle();
    expect(row(december(), 'b2')['amount'], 9500);
    await settle(tester);
    expect(says('超出 194'), findsNothing);
    expect(says('9,194／9,500'), findsOneWidget);
    expect(reads(), 2);
  });

  testWidgets('調整時被別的裝置改過，兩邊並排；選了才存', (tester) async {
    await openTab(tester, PlanTab.budget);
    await tap(tester, label('uiAppPlanAdjust').last);
    row(december(), 'b2')['amount'] = 12000;
    await type(tester, '9500');
    await tester.tap(label('uiAddSaveEdit'));
    await tester.pumpAndSettle();
    expect(label('uiAppPlanConflictTitle'), findsOneWidget);
    expect(find.text('12,000'), findsOneWidget);
    expect(row(december(), 'b2')['amount'], 12000);
    await tester.tap(label('uiAppPlanSaveMine'));
    await tester.pumpAndSettle();
    expect(row(december(), 'b2')['amount'], 9500);
    await settle(tester);
  });

  testWidgets('調整時選別的裝置改的，金額換過來，不會存這裡填的', (tester) async {
    await openTab(tester, PlanTab.budget);
    await tap(tester, label('uiAppPlanAdjust').last);
    row(december(), 'b2')['amount'] = 12000;
    await type(tester, '9500');
    await tester.tap(label('uiAddSaveEdit'));
    await tester.pumpAndSettle();
    await tap(tester, label('uiAppPlanUseTheirs'));
    expect(label('uiAppPlanConflictTitle'), findsNothing);
    await tester.tap(label('uiAddSaveEdit'));
    await tester.pumpAndSettle();
    expect(row(december(), 'b2')['amount'], 12000);
    await settle(tester);
  });

  testWidgets('設定整個月時有幾個被改過，並排列出來再選', (tester) async {
    await openTab(tester, PlanTab.budget);
    await tap(tester, label('uiAppPlanAdjustAll', {'month': 12}));
    await tap(tester, label('uiAppPlanNext'));
    await tap(tester, keyed('plan-row-food'));
    await type(tester, '8000');
    await tap(tester, label('uiAppPlanNext'));
    final food = december().firstWhere((b) => b['categoryId'] == 'food');
    food['amount'] = 9900;
    await tap(tester, keyed('plan-save'));
    expect(label('uiAppPlanConflictTitle'), findsOneWidget);
    expect(find.text('9,900'), findsWidgets);
    expect(label('uiAppPlanSaveMine'), findsOneWidget);
    expect(server.to('/api/budgets/${food['id']}', 'PUT'), isEmpty);
    await tap(tester, label('uiAppPlanUseTheirs'));
    expect(label('uiAppPlanConflictTitle'), findsNothing);
    await tap(tester, keyed('plan-save'));
    expect(
      december().firstWhere((b) => b['categoryId'] == 'food')['amount'],
      9900,
    );
    await settle(tester);
  });

  testWidgets('刪除前寫清楚是哪一個、多少錢，刪了可以復原', (tester) async {
    await openTab(tester, PlanTab.budget);
    await tap(tester, find.text('購物'));
    await tap(tester, label('uiAppPlanDeleteThis'));
    expect(says('購物的預算 4,000'), findsOneWidget);
    expect(label('uiAppPlanDeleteBudgetBody'), findsOneWidget);
    await tester.tap(label('commonDelete').last);
    await tester.pumpAndSettle();
    expect(december().any((b) => b['categoryId'] == 'shop'), isFalse);
    await tester.tap(label('uiAppUndo'));
    await tester.pumpAndSettle();
    expect(
      december().firstWhere((b) => b['categoryId'] == 'shop')['amount'],
      4000,
    );
    await settle(tester);
  });

  testWidgets('可以看過去的月份，不能翻到未來', (tester) async {
    server.budgets['2026-11'] = planBudgets();
    await openTab(tester, PlanTab.budget);
    ApIconButton next() => tester.widget(
      find.ancestor(
        of: find.byTooltip(trKey('dashboardFiltersNextMonth')),
        matching: find.byType(ApIconButton),
      ),
    );
    expect(next().onPressed, isNull);
    await tap(tester, find.byTooltip(trKey('dashboardFiltersPreviousMonth')));
    expect(says('11 月結餘'), findsOneWidget);
    expect(label('uiAppPlanAdjust'), findsNothing);
    expect(next().onPressed, isNotNull);
    await tap(tester, find.byTooltip(trKey('dashboardFiltersNextMonth')));
    expect(says('8,563'), findsOneWidget);
    await settle(tester);
  });

  testWidgets('還沒有預算時可以複製上個月，復原會全部拿掉', (tester) async {
    server.home['budget'] = null;
    server.budgets
      ..clear()
      ..['2026-11'] = planBudgets();
    await openTab(tester, PlanTab.budget);
    await tap(tester, label('uiAppPlanCopy', {'month': 11, 'count': 7}));
    expect(december(), hasLength(7));
    await tester.tap(label('uiAppUndo'));
    await tester.pumpAndSettle();
    expect(december(), isEmpty);
    await settle(tester);
  });

  testWidgets('設定預算：照平常花的帶入，改一個，確認後才存', (tester) async {
    server.home['budget'] = null;
    server.budgets.clear();
    await openTab(tester, PlanTab.budget);
    await tap(tester, label('uiAppPlanSetUp'));
    await tap(tester, label('uiAppPlanScopeAll'));
    await tap(tester, label('uiAppPlanNext'));
    await tap(tester, keyed('plan-row-food'));
    await type(tester, '8000');
    await tap(tester, label('uiAppPlanNext'));
    expect(server.to('/api/budgets', 'POST'), isEmpty);
    await tap(tester, keyed('plan-save'));
    final rows = {for (final b in december()) b['categoryId']: b['amount']};
    expect(rows['food'], 8000);
    expect(rows.keys, contains(null));
    expect(rows.keys, isNot(contains('learn')), reason: '沒有花過的不設');
    await settle(tester);
  });

  // ── 和網頁相同的說法與順序 ─────────────────────────────────

  testWidgets('預算：寫哪一個月、總預算、調整按鈕改的是總預算', (tester) async {
    await openTab(tester, PlanTab.budget);
    expect(find.text('2026 年 12 月'), findsOneWidget);
    expect(says('總預算 45,000'), findsOneWidget);
    await tap(tester, keyed('budget-adjust'));
    await type(tester, '50000');
    await tester.tap(label('uiAddSaveEdit'));
    await tester.pumpAndSettle();
    final total = december().firstWhere((b) => b['categoryId'] == null);
    expect(total['amount'], 50000);
    expect(says('總預算存好了，50,000'), findsOneWidget);
    await settle(tester);
  });

  testWidgets('預算：固定支出占幾成、列出還沒扣的，排在沒有設預算的前面', (tester) async {
    await openTab(tester, PlanTab.budget);
    final card = find.byType(BudgetFixedCard);
    Finder inside(String text) => find.descendant(
      of: card,
      matching: find.textContaining(text, findRichText: true),
    );
    expect(inside('固定支出'), findsWidgets);
    expect(inside('占總預算的'), findsOneWidget);
    expect(inside('健身房'), findsOneWidget);
    expect(inside('−1,200'), findsOneWidget);
    expect(
      tester.getTopLeft(card).dy,
      lessThan(tester.getTopLeft(find.byType(UnbudgetedCard)).dy),
    );
    await settle(tester);
  });

  testWidgets('目標：清單就看得到還差多少、照現在的速度', (tester) async {
    await openTab(tester, PlanTab.goals);
    expect(find.text('還差 15,000'), findsOneWidget);
    expect(says('照現在的速度：'), findsWidgets);
    // 存到的不用再說還差多少。
    expect(find.text('還差 0'), findsNothing);
    await settle(tester);
  });

  testWidgets('檢視者看到的空白只說還沒有，不教他做不能做的事', (tester) async {
    server
      ..goals = []
      ..loans = [];
    await ApiClient.instance.setActiveLedgerId('family', readOnly: true);
    await openTab(tester, PlanTab.goals);
    expect(label('uiAppPlanGoalsEmpty'), findsOneWidget);
    expect(label('uiAppPlanGoalsEmptyBody'), findsNothing);
    await settle(tester);
  });
}
