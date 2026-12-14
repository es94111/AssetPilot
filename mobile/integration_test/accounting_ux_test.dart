import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/app.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/ledger_screen.dart';
import 'package:assetpilot/screens/more_screen.dart';
import 'package:assetpilot/screens/reports_screen.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('phone navigation, quick accounting and month-specific reports', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() => ApiClient.instance.setActiveLedgerId(''));
    addTearDown(() => ApiClient.testClientFactory = null);
    Finder tab(String key) => find.byWidgetPredicate(
      (widget) => widget is NavigationDestination && widget.label == trKey(key),
    );
    final moreScroll = find.descendant(
      of: find.byType(MoreScreen),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    );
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
          result = {'data': [], 'totalPages': 0};
        }
      } else if (path == '/api/reports') {
        report = request.url;
        result = {'total': 120, 'categoryBreakdown': []};
      } else if (path == '/api/auth/me') {
        result = {
          'user': {'id': 'test-user'},
        };
      } else if (path == '/api/dashboard') {
        result = {
          'yearMonth': request.url.queryParameters['yearMonth'],
          'recent': [],
        };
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

      final navigation = tester.widget<NavigationBar>(
        find.byType(NavigationBar),
      );
      expect(
        navigation.destinations.cast<NavigationDestination>().map(
          (d) => d.label,
        ),
        [
          trKey('mobileLegacyHome'),
          trKey('uxBookkeeping'),
          trKey('featuresCommonStock'),
          trKey('mobileLegacyMore'),
        ],
      );
      final dashboard = find.byType(DashboardScreen);
      final quickAdd = find.descendant(
        of: dashboard,
        matching: find.byType(RecordButton),
      );
      expect(quickAdd, findsOneWidget);
      expect(
        tester.getSemantics(quickAdd).label,
        contains(trKey('mobileLegacyAddTransaction')),
      );
      await tester.tap(quickAdd);
      await tester.pumpAndSettle();

      final form = find.byType(TransactionFormScreen);
      expect(form, findsOneWidget);
      final fields = find.descendant(of: form, matching: find.byType(Text));
      expect(
        find.text(trKey('uxAdvancedOptions')),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(fields)
            .map((text) => text.data)
            .join(' | '),
      );
      expect(find.text(trKey('mobileLegacyNoteOptional')), findsNothing);
      final amount = find.widgetWithText(
        TextFormField,
        trKey('dashboardTableAmount'),
      );
      await tester.enterText(amount, '120');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('餐飲 › 午餐').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(trKey('commonSave')));
      await tester.pumpAndSettle();
      expect(form, findsNothing);
      expect(writes.single, containsPair('amount', 120));
      expect(writes.single, containsPair('type', 'expense'));

      await tester.tap(find.byTooltip(trKey('dashboardFiltersPreviousMonth')));
      await tester.pumpAndSettle();
      final expenseCard = find.text(trKey('dashboardOverviewExpense'));
      await tester.ensureVisible(expenseCard);
      await tester.tap(expenseCard);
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
      await tester.tap(find.byTooltip(trKey('commonNextPage')));
      await tester.pumpAndSettle();
      expect(find.text('明細 101'), findsOneWidget);
      expect(cashFlowRequest?.queryParameters, containsPair('page', '2'));
      await tester.tap(find.widgetWithIcon(OutlinedButton, Icons.tune));
      await tester.pumpAndSettle();
      final statsSwitch = find.widgetWithText(
        SwitchListTile,
        trKey('uxIncludedInStats'),
      );
      await tester.ensureVisible(statsSwitch);
      await tester.tap(statsSwitch);
      final apply = find.text(trKey('mobileLegacyApply'));
      await tester.ensureVisible(apply);
      await tester.tap(apply);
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
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      final reports = find.text(trKey('uxViewReports'));
      await tester.ensureVisible(reports);
      await tester.tap(reports);
      await tester.pumpAndSettle();
      final now = DateTime.now();
      final previous = DateTime(now.year, now.month - 1, 1);
      final expectedMonth =
          '${previous.year}-${previous.month.toString().padLeft(2, '0')}';
      expect(report?.queryParameters['from'], '$expectedMonth-01');
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
      await tester.tap(tab('uxBookkeeping'));
      await tester.pumpAndSettle();
      await tester.tap(tab('mobileLegacyHome'));
      await tester.pumpAndSettle();
      expect(find.byType(ReportsScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ReportsScreen), findsNothing);

      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      await tester.tap(tab('uxBookkeeping'));
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.byType(TransactionsScreen))).brightness,
        Brightness.dark,
      );
      expect(find.text(trKey('uxDrafts')), findsOneWidget);
      await tester.tap(find.text(trKey('mobileLegacyFilter')));
      await tester.pumpAndSettle();
      expect(find.text(trKey('mobileLegacyApply')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await tester.tap(tab('mobileLegacyMore'));
      await tester.pumpAndSettle();
      expect(find.text(trKey('uxLedgerTools')), findsOneWidget);
      final accountsTool = find.widgetWithText(ListTile, trKey('navAccounts'));
      expect(accountsTool, findsOneWidget);
      final toolSearch = find.widgetWithText(TextField, trKey('uxFindTool'));
      await tester.enterText(toolSearch, trKey('navAccounts'));
      await tester.pumpAndSettle();
      expect(accountsTool, findsOneWidget);
      expect(
        find.widgetWithText(ListTile, trKey('ledgerSwitchTitle')),
        findsNothing,
      );
      await tester.enterText(toolSearch, 'zzzz');
      await tester.pumpAndSettle();
      expect(find.text(trKey('uxNoToolMatches')), findsOneWidget);
      expect(accountsTool, findsNothing);
      await tester.tap(find.byTooltip(trKey('commonClear')));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(accountsTool, findsOneWidget);

      final ledgerTool = find.widgetWithText(
        ListTile,
        trKey('ledgerSwitchTitle'),
      );
      await tester.ensureVisible(ledgerTool);
      await tester.tap(ledgerTool);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(trKey('ledgerCreate')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(trKey('commonCancel')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.text('唯讀測試帳本'));
      await tester.pumpAndSettle();
      expect(find.byType(LedgerScreen), findsOneWidget);
      expect(ApiClient.instance.activeLedgerReadOnly, isTrue);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      await tester.ensureVisible(accountsTool);
      await tester.tap(accountsTool);
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        3,
      );
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(
        find.byTooltip(trKey('featuresAccountsRepaymentTitle')),
        findsNothing,
      );
      await tester.tap(find.text('現金帳戶（測試）'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      final budgetsTool = find.widgetWithText(
        ListTile,
        trKey('mobileLegacyBudgets'),
      );
      await tester.scrollUntilVisible(budgetsTool, 140, scrollable: moreScroll);
      await tester.tap(budgetsTool);
      await tester.pumpAndSettle();
      expect(find.text(trKey('featuresBudgetAddBudget')), findsNothing);

      tester.platformDispatcher.textScaleFactorTestValue = 1;
      tester.view.physicalSize = Size(844, 390) * tester.view.devicePixelRatio;
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(tester.takeException(), isNull);

      tester.view.resetPhysicalSize();
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(tab('mobileLegacyHome'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(reports);
      await tester.tap(reports);
      await tester.pumpAndSettle();
      expect(find.byType(ReportsScreen), findsOneWidget);

      viewerRevoked = true;
      await tester.tap(tab('mobileLegacyMore'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(ledgerTool, -140, scrollable: moreScroll);
      await tester.tap(ledgerTool);
      await tester.pumpAndSettle();
      expect(find.byType(LedgerScreen), findsOneWidget);
      expect(ApiClient.instance.activeLedgerId, isEmpty);
      await tester.tap(tab('mobileLegacyHome'));
      await tester.pumpAndSettle();
      expect(find.byType(DashboardScreen), findsOneWidget);
      expect(find.byType(ReportsScreen), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await ApiClient.instance.setActiveLedgerId(
        'viewer-ledger',
        readOnly: true,
      );
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      expect(ApiClient.instance.activeLedgerId, isEmpty);
      expect(find.byType(RecordButton), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });
}
