import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/app.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/screens/accounts/account_detail.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/ledger_screen.dart';
import 'package:assetpilot/screens/more_screen.dart';
import 'package:assetpilot/screens/reports_screen.dart';
import 'package:assetpilot/screens/settings/edit_sheet.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/nav_bar.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

/// 手機上從記一筆、下鑽、報表、換帳本到離開的完整流程。
///
/// `test/app_flow_test.dart` 每次都跑，`integration_test/` 在真的裝置上跑同一段。
Future<void> runAppFlow(WidgetTester tester) async {
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetViewInsets);
  addTearDown(() => ApiClient.instance.setActiveLedgerId(''));
  addTearDown(() => ApiClient.testClientFactory = null);
  Finder tab(String key) => find.byWidgetPredicate(
    (widget) =>
        widget is Semantics &&
        widget.properties.selected != null &&
        widget.properties.label == trKey(key),
  );
  void expectTab(String key) =>
      expect(tester.widget<Semantics>(tab(key)).properties.selected, isTrue);
  final moreScroll = find.descendant(
    of: find.byType(MoreScreen),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    ),
  );
  Finder inMore(String key) => find.descendant(
    of: find.byType(MoreScreen),
    matching: find.text(trKey(key)),
  );
  // 模擬器會真的跳出鍵盤，一般測試環境自己放一個：底部的導覽會收起，頁面變矮。
  final real = tester.binding is LiveTestWidgetsFlutterBinding;
  Future<void> keyboard({required bool open}) async {
    if (!real) {
      tester.view.viewInsets = open
          ? FakeViewPadding(bottom: 320 * tester.view.devicePixelRatio)
          : FakeViewPadding.zero;
    }
    await tester.pumpAndSettle();
  }

  // 捲到中間，才不會被首頁固定的頂欄蓋住。
  Future<void> showOnHome(Finder target) =>
      Scrollable.ensureVisible(tester.element(target), alignment: .5);
  final writes = <Map<String, dynamic>>[];
  Uri? report;
  Uri? cashFlowRequest;
  var viewerRevoked = false;
  ApiClient.testClientFactory = () => MockClient((request) async {
    Object result = {};
    final path = request.url.path;
    if (request.method == 'POST' && path == '/api/transactions') {
      writes.add(jsonDecode(request.body) as Map<String, dynamic>);
      result = {'id': 'test-transaction'};
    } else if (path == '/api/accounts') {
      result = [
        {
          'id': 'cash',
          'name': '現金帳戶（測試）',
          'currency': 'TWD',
          'category': 'cash',
        },
      ];
    } else if (path == '/api/categories') {
      result = [
        {'id': 'food', 'name': '餐飲', 'type': 'expense', 'isParent': true},
        {'id': 'lunch', 'name': '午餐', 'type': 'expense', 'parentId': 'food'},
      ];
    } else if (path == '/api/transactions') {
      if (request.url.queryParameters['type'] == 'expense') {
        cashFlowRequest = request.url;
        final nextPage = request.url.queryParameters['page'] == '2';
        result = {
          'data': List.generate(nextPage ? 1 : 100, (index) {
            final id = nextPage ? 101 : index + 1;
            return {
              'id': 'expense-$id',
              'type': 'expense',
              'note': '明細 $id',
              'amount': 1,
              'date': request.url.queryParameters['dateFrom'],
            };
          }),
          'totalPages': 2,
        };
      } else {
        // 這個月沒有交易，但整本帳有，所以不是新帳號。
        final any = request.url.queryParameters['limit'] == '1';
        result = {
          'data': [],
          'total': any ? 101 : 0,
          'totalPages': any ? 101 : 0,
        };
      }
    } else if (path == '/api/reports') {
      report = request.url;
      result = {'total': 120, 'categoryBreakdown': []};
    } else if (path == '/api/auth/me') {
      result = {
        'user': {'id': 'test-user'},
      };
    } else if (path == '/api/home') {
      final now = DateTime.now();
      final today = now.toIso8601String().substring(0, 10);
      final asked = request.url.queryParameters['yearMonth'];
      result = {
        'today': today,
        'hour': 12,
        'yearMonth': asked ?? today.substring(0, 7),
        'current': asked == null,
        'daysLeft': 1,
        'income': 0,
        'expense': 120,
        'net': -120,
        'daily': [120],
        'categories': [
          {
            'categoryId': 'food',
            'name': '餐飲',
            'color': '#AA4455',
            'amount': 120,
            'previous': 0,
          },
        ],
        'recent': [],
      };
    } else if (path == '/api/net-worth') {
      result = {'points': []};
    } else if (path == '/api/ledgers') {
      result = [
        {'id': '', 'name': '', 'role': 'owner', 'isPersonal': true},
        if (!viewerRevoked)
          {
            'id': 'viewer-ledger',
            'name': '唯讀測試帳本',
            'role': 'viewer',
            'isShared': true,
          },
      ];
    } else if (path == '/api/recurring' || path == '/api/budgets') {
      result = [];
    }
    return http.Response(
      jsonEncode(result),
      200,
      headers: {'content-type': 'application/json'},
    );
  });

  final semantics = tester.ensureSemantics();
  try {
    final app = MaterialApp(
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('zh', 'TW')],
      locale: const Locale('zh', 'TW'),
      theme: buildAssetPilotTheme(Brightness.light),
      darkTheme: buildAssetPilotTheme(Brightness.dark),
      home: HomeShell(onLoggedOut: () {}),
    );
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    ConnectivityService.instance.isOnline.value = true;

    for (final key in [
      'mobileLegacyHome',
      'mobileLegacyTransactions',
      'uiAppInvest',
      'mobileLegacyMore',
    ]) {
      expect(tab(key), findsOneWidget);
    }
    expect(find.byType(DashboardScreen), findsOneWidget);
    await tester.tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.button == true &&
            widget.properties.label == trKey('mobileLegacyAddTransaction'),
      ),
    );
    await tester.pumpAndSettle();

    final form = find.byType(TransactionFormScreen);
    expect(form, findsOneWidget);
    // 一頁完成：金額有自己的數字鍵，選填的欄位收在小標籤與「更多」。
    expect(
      find.descendant(of: form, matching: find.byType(EditableText)),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('add-more')), findsOneWidget);
    expect(find.text(trKey('mobileLegacyNoteOptional')), findsNothing);
    for (final key in ['1', '2', '0']) {
      await tester.tap(find.bySemanticsLabel(key).last);
    }
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('add-category-lunch')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-save')));
    await tester.pumpAndSettle();
    expect(form, findsNothing);
    expect(writes.single, containsPair('amount', 120));
    expect(writes.single, containsPair('type', 'expense'));

    await tester.tap(find.byTooltip(trKey('dashboardFiltersPreviousMonth')));
    await tester.pumpAndSettle();
    final category = find.text('餐飲');
    await showOnHome(category);
    await tester.pumpAndSettle();
    await tester.tap(category);
    await tester.pumpAndSettle();
    final month = DateTime(DateTime.now().year, DateTime.now().month - 1);
    final ym = '${month.year}-${month.month.toString().padLeft(2, '0')}';
    expect(cashFlowRequest?.queryParameters, containsPair('type', 'expense'));
    expect(
      cashFlowRequest?.queryParameters,
      containsPair('includedInStats', '1'),
    );
    expect(
      cashFlowRequest?.queryParameters,
      containsPair('dateFrom', '$ym-01'),
    );
    expect(
      cashFlowRequest?.queryParameters,
      containsPair(
        'dateTo',
        '$ym-${DateTime(month.year, month.month + 1, 0).day}',
      ),
    );
    // 捲到底自動載入下一頁。
    final list = find.descendant(
      of: find.byType(TransactionsScreen),
      matching: find.byType(CustomScrollView),
    );
    await tester.dragUntilVisible(
      find.text('明細 101'),
      list,
      const Offset(0, -400),
      maxIteration: 200,
    );
    await tester.pumpAndSettle();
    expect(find.text('明細 101'), findsOneWidget);
    expect(cashFlowRequest?.queryParameters, containsPair('page', '2'));
    // 篩選標籤在清單最上面。
    final filters = find.widgetWithIcon(ApChip, ApIcons.slidersHorizontal);
    await tester.dragUntilVisible(
      filters,
      list,
      const Offset(0, 400),
      maxIteration: 200,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(filters);
    await tester.pumpAndSettle();
    await tester.tap(filters);
    await tester.pumpAndSettle();
    final statsSwitch = find.text(trKey('uiAppTxStatsOnly'));
    await tester.ensureVisible(statsSwitch);
    await tester.pumpAndSettle();
    await tester.tap(statsSwitch);
    await tester.pumpAndSettle();
    await tester.tap(find.text(trKey('mobileLegacyApply')));
    await tester.pumpAndSettle();
    expect(cashFlowRequest?.queryParameters, containsPair('page', '1'));
    expect(
      cashFlowRequest?.queryParameters.containsKey('includedInStats'),
      isFalse,
    );
    expect(
      cashFlowRequest?.queryParameters,
      containsPair('dateFrom', '$ym-01'),
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(TransactionsScreen), findsNothing);
    final reports = find.descendant(
      of: find.byType(DashboardScreen),
      matching: find.text(trKey('uiAppReports')),
    );
    await showOnHome(reports);
    await tester.pumpAndSettle();
    await tester.tap(reports);
    await tester.pumpAndSettle();
    final now = DateTime.now();
    final previous = DateTime(now.year, now.month - 1, 1);
    final expectedMonth =
        '${previous.year}-${previous.month.toString().padLeft(2, '0')}';
    expect(report?.queryParameters['from'], '$expectedMonth-01');
    expectTab('mobileLegacyHome');
    await tester.tap(tab('mobileLegacyTransactions'));
    await tester.pumpAndSettle();
    await tester.tap(tab('mobileLegacyHome'));
    await tester.pumpAndSettle();
    expect(find.byType(ReportsScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ReportsScreen), findsNothing);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    await tester.tap(tab('mobileLegacyTransactions'));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byType(TransactionsScreen))).brightness,
      Brightness.dark,
    );
    expect(find.byTooltip(trKey('uiAppTxDrafts')), findsOneWidget);
    await tester.ensureVisible(filters);
    await tester.pumpAndSettle();
    await tester.tap(filters);
    await tester.pumpAndSettle();
    expect(find.text(trKey('mobileLegacyApply')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(tab('mobileLegacyMore'));
    await tester.pumpAndSettle();
    expect(find.text(trKey('uxBookkeeping')), findsOneWidget);
    final accountsTool = inMore('uiShellNavAccounts');
    expect(accountsTool, findsOneWidget);
    final toolSearch = find.widgetWithText(TextField, trKey('uxFindTool'));
    await tester.enterText(toolSearch, trKey('navAccounts'));
    await keyboard(open: true);
    // 鍵盤打開後，剛打的字還在，才會有清除的按鈕。
    expect(find.byTooltip(trKey('commonClear')), findsOneWidget);
    expect(accountsTool, findsOneWidget);
    expect(inMore('ledgerSwitchTitle'), findsNothing);
    await tester.enterText(toolSearch, 'zzzz');
    await tester.pumpAndSettle();
    expect(find.text(trKey('uxNoToolMatches')), findsOneWidget);
    expect(accountsTool, findsNothing);
    await tester.tap(find.byTooltip(trKey('commonClear')));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await keyboard(open: false);
    expect(accountsTool, findsOneWidget);

    final ledgerTool = inMore('ledgerSwitchTitle');
    await tester.ensureVisible(ledgerTool);
    await tester.tap(ledgerTool);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(trKey('uiLedgersCreate')));
    await tester.pumpAndSettle();
    expect(find.byType(EditSheet), findsOneWidget);
    // iPhone 是「關閉」兩個字，Android 是 ✕。
    final close = find.text(trKey('commonClose'));
    await tester.tap(
      close.evaluate().isEmpty
          ? find.byTooltip(trKey('commonClose')).last
          : close,
    );
    await tester.pumpAndSettle();
    expect(find.byType(EditSheet), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    // 點帳本只是看，按「切換」才換過去。
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('ledger-viewer-ledger')),
        matching: find.text(trKey('uiAppSettingsSwitch')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LedgerScreen), findsOneWidget);
    expect(ApiClient.instance.activeLedgerReadOnly, isTrue);
    await tester.tap(find.byTooltip('返回').last);
    await tester.pumpAndSettle();

    // 檢視者的提示蓋在底部導覽上面，功能要捲到畫面中間才點得到。
    await showOnHome(accountsTool);
    await tester.pumpAndSettle();
    await tester.tap(accountsTool);
    await tester.pumpAndSettle();
    expectTab('mobileLegacyMore');
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(
      find.byTooltip(trKey('featuresAccountsRepaymentTitle')),
      findsNothing,
    );
    await tester.tap(find.text('現金帳戶（測試）'));
    await tester.pumpAndSettle();
    // 檢視者點帳戶是打開明細來看，不會看到任何能改的動作。
    expect(find.byType(AccountDetailView), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    for (final key in [
      'uiAppAccEdit',
      'commonDelete',
      'uiAppAccRepay',
      'uiAppAccDisable',
    ]) {
      expect(find.text(trKey(key)), findsNothing, reason: key);
      expect(find.byTooltip(trKey(key)), findsNothing, reason: key);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AccountDetailView), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    final budgetsTool = inMore('uiShellTabsBudget');
    await tester.scrollUntilVisible(budgetsTool, 140, scrollable: moreScroll);
    await showOnHome(budgetsTool);
    await tester.pumpAndSettle();
    await tester.tap(budgetsTool);
    await tester.pumpAndSettle();
    // 唯讀的人只看到還沒有預算，看不到設定與新增，也不教他設定。
    expect(find.textContaining('月還沒有預算'), findsOneWidget);
    expect(find.text(trKey('uiAppPlanEmptyBody')), findsNothing);
    expect(find.text(trKey('uiAppPlanSetUp')), findsNothing);
    expect(find.text(trKey('uiAppPlanAddCategory')), findsNothing);

    tester.platformDispatcher.textScaleFactorTestValue = 1;
    tester.view.physicalSize = Size(844, 390) * tester.view.devicePixelRatio;
    await tester.pumpAndSettle();
    expect(find.byType(ApNavBar), findsOneWidget);
    expect(find.byType(ApNavRail), findsNothing);
    expect(tester.takeException(), isNull);

    tester.view.resetPhysicalSize();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回').last);
    await tester.pumpAndSettle();
    await tester.tap(tab('mobileLegacyHome'));
    await tester.pumpAndSettle();
    await showOnHome(reports);
    await tester.pumpAndSettle();
    await tester.tap(reports);
    await tester.pumpAndSettle();
    expect(find.byType(ReportsScreen), findsOneWidget);

    viewerRevoked = true;
    await tester.tap(tab('mobileLegacyMore'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(ledgerTool, -140, scrollable: moreScroll);
    await showOnHome(ledgerTool);
    await tester.pumpAndSettle();
    await tester.tap(ledgerTool);
    await tester.pumpAndSettle();
    expect(find.byType(LedgerScreen), findsOneWidget);
    expect(ApiClient.instance.activeLedgerId, isEmpty);
    await tester.tap(tab('mobileLegacyHome'));
    await tester.pumpAndSettle();
    expect(find.byType(DashboardScreen), findsOneWidget);
    expect(find.byType(ReportsScreen), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await ApiClient.instance.setActiveLedgerId('viewer-ledger', readOnly: true);
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    expect(ApiClient.instance.activeLedgerId, isEmpty);
    expect(find.byType(DashboardScreen), findsOneWidget);
    expect(find.text(trKey('uiAppHomeReadOnly')), findsNothing);
  } finally {
    semantics.dispose();
  }
}
