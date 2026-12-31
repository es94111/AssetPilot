// 固定收支、目標、貸款的表單：舊內容不會弄丟、不會多存一筆、兩邊都改過時讓人選。
import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/plan/plan_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fixture.dart';

void main() {
  late PlanServer server;

  setUp(() async {
    server = PlanServer()..start();
    await ApiClient.instance.setActiveLedgerId('personal:test');
  });

  Future<void> open(WidgetTester tester, PlanTab tab) async {
    tester.view
      ..physicalSize = const Size(400, 2600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: PlanScreen(tab: tab),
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

  Finder label(String key, [Json vars = const {}]) =>
      find.text(trKey(key, vars));
  Finder says(String text) => find.textContaining(text, findRichText: true);
  Finder keyed(String key) => find.byKey(ValueKey(key));
  Finder field(String key) => find.ancestor(
    of: find.text(trKey(key)),
    matching: find.byWidgetPredicate((w) => '${w.runtimeType}' == 'PlanPick'),
  );

  /// 提示和重讀的計時器都跑完。
  Future<void> settle(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 12));

  Future<void> amount(WidgetTester tester, String key, String digits) async {
    await tap(tester, field(key));
    for (final digit in digits.split('')) {
      await tester.tap(find.widgetWithText(InkWell, digit).last);
      await tester.pump();
    }
    await tap(tester, keyed('add-save'));
  }

  Json row(List<Json> rows, String id) => rows.firstWhere((r) => r['id'] == id);

  // ── 固定收支 ───────────────────────────────────────────────

  testWidgets('編輯時帶入原本的名稱，只改金額不會弄丟其他內容', (tester) async {
    await open(tester, PlanTab.recurring);
    await tap(tester, keyed('recurring-r2'));
    await tap(tester, label('commonEdit'));
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      '健身房',
    );
    await amount(tester, 'dashboardTableAmount', '1300');
    await tap(tester, keyed('plan-save'));
    final saved = row(server.rules, 'r2');
    expect(saved['amount'], 1300);
    expect(saved['note'], '健身房');
    expect(saved['categoryId'], 'gym');
    expect(saved['startDate'], '2026-03-28');
    expect(says('−1,300'), findsOneWidget);
    await settle(tester);
  });

  testWidgets('外幣的原幣、匯率與手續費都帶得回來', (tester) async {
    await open(tester, PlanTab.recurring);
    await tap(tester, keyed('recurring-r4'));
    await tap(tester, label('commonEdit'));
    expect(says(r'US$20.00'), findsOneWidget);
    expect(find.text('32'), findsOneWidget);
    expect(find.text('10'), findsOneWidget);
    await tap(tester, keyed('plan-save'));
    final saved = row(server.rules, 'r4');
    expect((saved['currency'], saved['amount']), ('USD', 640));
    expect(saved['fxFee'], 10);
    await settle(tester);
  });

  testWidgets('新增時看得到接下來三次，填過金額後換帳戶不會換幣別', (tester) async {
    await open(tester, PlanTab.recurring);
    await tap(tester, keyed('plan-add'));
    expect(find.text('1 月 24 日（週日）'), findsOneWidget);
    expect(find.text('2 月 24 日（週三）'), findsOneWidget);
    await amount(tester, 'dashboardTableAmount', '390');
    await tap(tester, field('featuresCommonAccount'));
    await tap(tester, find.text('美元帳戶'));
    expect(
      find.descendant(
        of: field('featuresCommonCurrency'),
        matching: find.text('TWD'),
      ),
      findsOneWidget,
    );
    // 沒選分類不能存，說缺什麼。
    await tap(tester, keyed('plan-save'));
    expect(server.to('/api/recurring', 'POST'), isEmpty);
    expect(label('mobileLegacySelectACategory'), findsOneWidget);
    await settle(tester);
  });

  testWidgets('停住的排最前面，修正時指出要重選的帳戶', (tester) async {
    await open(tester, PlanTab.recurring);
    expect(
      tester.getTopLeft(label('uiRecurringTrouble', {'count': 1})).dy,
      lessThan(tester.getTopLeft(label('uiAppPlanWithinWeek')).dy),
    );
    await tap(tester, label('uiAppPlanFix'));
    await tap(tester, keyed('plan-save'));
    expect(server.to('/api/recurring/r7', 'PUT'), isEmpty);
    await tap(tester, field('featuresCommonAccount'));
    // 停用的信用卡選了也不會記，所以不在裡面。
    expect(find.text('舊信用卡'), findsNothing);
    await tap(tester, find.text('玉山銀行').last);
    await tap(tester, keyed('plan-save'));
    expect(row(server.rules, 'r7')['accountId'], 'bank');
    expect(label('uiRecurringTrouble', {'count': 1}), findsNothing);
    await settle(tester);
  });

  testWidgets('恢復暫停的那一筆；刪除前寫名稱、多久一次、多少錢', (tester) async {
    await open(tester, PlanTab.recurring);
    await tap(tester, label('uiAppPlanResume'));
    expect(row(server.rules, 'r8')['isActive'], isTrue);
    await settle(tester);
    await tap(tester, keyed('recurring-r5'));
    await tap(tester, label('commonDelete'));
    expect(says('「汽車保險」（每年'), findsOneWidget);
    expect(label('uiAppPlanDeleteRecurringBody'), findsOneWidget);
    await tester.tap(label('commonDelete').last);
    await tester.pumpAndSettle();
    expect(server.rules.any((r) => r['id'] == 'r5'), isFalse);
    expect(keyed('recurring-r5'), findsNothing);
    await settle(tester);
  });

  testWidgets('建議過期時說清楚，再按一次當成自己新增的', (tester) async {
    server.suggestions = [
      {
        'type': 'expense',
        'amount': 299,
        'suggestedAmount': 299,
        'currency': 'TWD',
        'fxRate': '1',
        'categoryId': 'stream',
        'accountId': 'card',
        'frequency': 'monthly',
        'occurrences': 4,
        'suggestedStartDate': '2027-01-08',
        'sampleNote': '音樂訂閱',
        'signature': 's1',
      },
    ];
    await open(tester, PlanTab.recurring);
    await tap(tester, label('featuresSmartAssistCreateRecurring'));
    server.refused['POST /api/recurring'] = (409, {'error': 'stale'});
    await tap(tester, keyed('plan-save'));
    expect(label('uiAppPlanSuggestionOld'), findsOneWidget);
    await tap(tester, keyed('plan-save'));
    final sent = server.to('/api/recurring', 'POST').toList();
    expect(sent.first.body, contains('smartSuggestionSignature'));
    expect(sent.last.body, isNot(contains('smartSuggestionSignature')));
    expect(server.rules.last['note'], '音樂訂閱');
    await settle(tester);
  });

  // ── 目標與貸款 ─────────────────────────────────────────────

  testWidgets('新增目標時斷線：不說存好，連上後再按一次也只有一筆', (tester) async {
    await open(tester, PlanTab.goals);
    await tap(tester, label('uiAppPlanAddGoal'));
    await tester.enterText(find.byType(TextField).first, '相機');
    await amount(tester, 'uiAppPlanGoalAmount', '30000');
    await tap(tester, field('featuresCommonAccount'));
    await tap(tester, find.text('旅行基金'));
    server.lost.add('POST /api/goals');
    server.dropAfter = 'POST /api/goals';
    await tap(tester, keyed('plan-save'));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(label('uiAppPlanUnsure'), findsOneWidget);
    expect(find.text('相機'), findsOneWidget, reason: '填的內容還在');
    server.down = false;
    await tap(tester, keyed('plan-save'));
    expect(server.goals.where((g) => g['name'] == '相機'), hasLength(1));
    expect(server.to('/api/goals', 'POST'), hasLength(1));
    expect(find.text('相機'), findsOneWidget);
    await settle(tester);
  });

  /// 第一次還在路上就改了 [key] 的金額再存：同一個識別碼，帳上只有一筆。
  Future<void> again(
    WidgetTester tester,
    String path,
    String key,
    String digits,
  ) async {
    server.delayFirst = true;
    await tap(tester, keyed('plan-save'));
    expect(label('uiAppPlanUnsure'), findsOneWidget);
    await amount(tester, key, digits);
    await tap(tester, keyed('plan-save'));
    final sent = [
      for (final request in server.to(path, 'POST'))
        jsonDecode(request.body) as Json,
    ];
    expect(sent, hasLength(2));
    expect(sent.first['clientRef'], matches(RegExp(r'^[a-f0-9]{32}$')));
    expect(sent.last['clientRef'], sent.first['clientRef']);
    await settle(tester);
  }

  testWidgets('固定收支第一次晚到，改過金額再存：只有一筆，是新的金額', (tester) async {
    await open(tester, PlanTab.recurring);
    final before = server.rules.length;
    await tap(tester, keyed('plan-add'));
    await amount(tester, 'dashboardTableAmount', '390');
    await tap(
      tester,
      find.byWidgetPredicate(
        (w) => '${w.runtimeType}' == 'RecurringCategoryPick',
      ),
    );
    await tap(tester, find.text('房租').last);
    await again(tester, '/api/recurring', 'dashboardTableAmount', '300');
    expect(server.rules, hasLength(before + 1));
    expect(server.rules.last['amount'], 300);
  });

  testWidgets('貸款第一次晚到，改過金額再存：只有一筆，是新的金額', (tester) async {
    await open(tester, PlanTab.goals);
    final before = server.loans.length;
    await tap(tester, label('uiAppPlanAddLoan'));
    for (final (at, text) in ['機車貸款', '2.5', '24'].indexed) {
      await tester.enterText(find.byType(TextField).at(at), text);
    }
    await amount(tester, 'uiGoalsPlanPrincipalField', '60000');
    await again(tester, '/api/repayment-plans', 'uiGoalsPlanPrincipalField', '50000');
    expect(server.loans, hasLength(before + 1));
    expect(server.loans.last['principal'], 50000);
  });

  testWidgets('目標在別的裝置改過：兩邊並排，選那邊的就換成那邊的', (tester) async {
    await open(tester, PlanTab.goals);
    await tap(tester, find.text('日本旅行'));
    await tap(tester, find.byTooltip(trKey('commonEdit')));
    row(server.goals, 'g1')
      ..['targetAmount'] = 80000
      ..['updatedAt'] = 1500;
    await amount(tester, 'uiAppPlanGoalAmount', '70000');
    await tap(tester, keyed('plan-save'));
    expect(label('uiAppPlanConflictTitle'), findsOneWidget);
    expect(find.text('80,000'), findsOneWidget);
    expect(label('uiAppPlanSaveMine'), findsOneWidget);
    expect(server.to('/api/goals/g1', 'PUT'), isEmpty);
    await tap(tester, label('uiAppPlanUseTheirs'));
    expect(label('uiAppPlanConflictTitle'), findsNothing);
    expect(
      find.descendant(
        of: field('uiAppPlanGoalAmount'),
        matching: find.textContaining('80,000'),
      ),
      findsOneWidget,
    );
    await settle(tester);
  });

  testWidgets('改貸款時保留 App 看不到的帳戶', (tester) async {
    await open(tester, PlanTab.goals);
    await tap(tester, find.text('車貸'));
    await tap(tester, find.byTooltip(trKey('commonEdit')));
    await tester.enterText(find.byType(TextField).first, '新車貸');
    await tap(tester, keyed('plan-save'));
    final saved = server.loans.single;
    expect((saved['name'], saved['accountId']), ('新車貸', 'bank'));
    expect((saved['principal'], saved['periods']), (500000, 60));
    await settle(tester);
  });

  testWidgets('刪除貸款前寫清楚只刪試算，刪掉後回到清單', (tester) async {
    await open(tester, PlanTab.goals);
    await tap(tester, find.text('車貸'));
    await tap(tester, find.byTooltip(trKey('commonDelete')));
    expect(label('uiAppPlanDeleteLoanBody'), findsOneWidget);
    await tester.tap(label('commonDelete').last);
    await tester.pumpAndSettle();
    expect(server.loans, isEmpty);
    expect(find.text('換車頭期款'), findsOneWidget);
    expect(find.text('車貸'), findsNothing);
    await settle(tester);
  });

  testWidgets('改到一半要離開時先問', (tester) async {
    await open(tester, PlanTab.goals);
    await tap(tester, label('uiAppPlanAddGoal'));
    await tester.enterText(find.byType(TextField).first, '相機');
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(label('uiAppPlanLeave'), findsOneWidget);
    await tap(tester, label('uiAppPlanLeaveDo'));
    expect(find.text('換車頭期款'), findsOneWidget);
    expect(server.to('/api/goals', 'POST'), isEmpty);
  });
}
