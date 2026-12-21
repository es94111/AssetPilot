import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/format.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/transaction_detail_screen.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _jsonResponse(Object? body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

String _ymd(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

DateTime _previousMonth() {
  final now = DateTime.now();
  return DateTime(now.year, now.month - 1);
}

List<Map<String, dynamic>> _transactions(DateTime day) => [
  for (var index = 1; index <= 20; index++)
    {
      'id': 'fixture-$index',
      'type': 'expense',
      'date': _ymd(day),
      'amount': 100 + index,
      'categoryId': 'food-child',
      'accountId': 'cash',
      'note': '假資料交易 $index',
    },
];

void _installFakeApi(DateTime day, List<http.Request> transactionRequests) {
  final transactionRows = _transactions(day);
  ApiClient.testClientFactory = () => MockClient((request) async {
    switch (request.url.path) {
      case '/api/dashboard':
        return _jsonResponse({
          'yearMonth': request.url.queryParameters['yearMonth'],
          'income': 0,
          'expense': 120,
          'net': -120,
          'todayExpense': 0,
          'bankBalance': 10000,
          'stockMarketValue': 0,
          'catBreakdown': [
            {
              'categoryId': 'food-child',
              'name': '早餐',
              'color': '#AA4455',
              'total': 120,
              'parentId': 'food-parent',
              'parentName': '餐飲',
              'parentColor': '#AA4455',
            },
          ],
          'recent': [
            {
              'id': 'home-recent',
              'type': 'expense',
              'date': _ymd(day),
              'amount': 120,
              'currency': 'TWD',
              'categoryId': 'food-child',
              'cat_name': '早餐',
              'accountId': 'cash',
              'note': '首頁最近交易',
            },
          ],
        });
      case '/api/reports':
        return _jsonResponse({
          'dailyMap': {_ymd(day): 120},
        });
      case '/api/transactions':
        transactionRequests.add(request);
        expect(
          request.headers[ApiClient.ledgerHeader],
          'personal:widget-fixture',
        );
        return _jsonResponse({'data': transactionRows, 'totalPages': 1});
      case '/api/transactions/fixture-12':
        expect(request.method, 'PUT');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        transactionRows[11]['note'] = body['note'];
        return _jsonResponse({'ok': true});
      case '/api/transactions/fixture-12/attachments':
        return _jsonResponse([]);
      case '/api/categories':
        return _jsonResponse([
          {
            'id': 'food-parent',
            'name': '餐飲',
            'type': 'expense',
            'color': '#AA4455',
            'parentId': '',
          },
          {
            'id': 'food-child',
            'name': '早餐',
            'type': 'expense',
            'color': '#AA4455',
            'parentId': 'food-parent',
          },
        ]);
      case '/api/accounts':
        expect(
          request.headers[ApiClient.ledgerHeader],
          'personal:widget-fixture',
        );
        return _jsonResponse([
          {
            'id': 'cash',
            'name': '現金',
            'type': 'cash',
            'balance': 10000,
            'currency': 'TWD',
          },
        ]);
      case '/api/budgets':
        return _jsonResponse([]);
      default:
        throw StateError('Unexpected fixture request ${request.url}');
    }
  });
}

double _scrollOffset(WidgetTester tester, Type pageType) {
  final page = find.byType(pageType, skipOffstage: false).last;
  final scrollable = find
      .descendant(
        of: page,
        matching: find.byType(Scrollable, skipOffstage: false),
        skipOffstage: false,
      )
      .first;
  return tester.state<ScrollableState>(scrollable).position.pixels;
}

Future<List<http.Request>> _openPreviousMonthDashboard(
  WidgetTester tester, {
  bool readOnly = false,
}) async {
  await initializeDateFormatting(appIntlLocaleTag);
  SharedPreferences.setMockInitialValues({});
  await ApiClient.instance.setActiveLedgerId(
    'personal:widget-fixture',
    readOnly: readOnly,
  );
  final day = DateTime(_previousMonth().year, _previousMonth().month, 12);
  final requests = <http.Request>[];
  _installFakeApi(day, requests);
  addTearDown(() async {
    ApiClient.testClientFactory = null;
    await ApiClient.instance.clearActiveLedger();
  });

  await tester.pumpWidget(const MaterialApp(home: DashboardScreen()));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip(trKey('dashboardFiltersPreviousMonth')));
  await tester.pumpAndSettle();
  return requests;
}

Future<void> _openAndReturnFromDetail(
  WidgetTester tester,
  List<http.Request> requests, {
  required String expectedDate,
  required String? expectedCategoryId,
  DateTime? expectedMonth,
}) async {
  expect(requests, hasLength(1));
  final query = requests.single.url.queryParameters;
  expect(query['type'], 'expense');
  expect(query['includedInStats'], '1');
  if (expectedDate.isNotEmpty) {
    expect(query['dateFrom'], expectedDate);
    expect(query['dateTo'], expectedDate);
  } else if (expectedMonth != null) {
    expect(
      query['dateFrom'],
      _ymd(DateTime(expectedMonth.year, expectedMonth.month)),
    );
    expect(
      query['dateTo'],
      _ymd(DateTime(expectedMonth.year, expectedMonth.month + 1, 0)),
    );
  } else {
    expect(query.containsKey('dateFrom'), isFalse);
    expect(query.containsKey('dateTo'), isFalse);
  }
  if (expectedCategoryId != null) {
    expect(query['categoryId'], expectedCategoryId);
  }

  final target = find.text('假資料交易 12');
  await tester.drag(find.byType(ListView).last, const Offset(0, -900));
  await tester.pumpAndSettle();
  expect(target, findsOneWidget);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  final listTop = tester.getTopLeft(target).dy;
  final listOffset = _scrollOffset(tester, TransactionsScreen);

  await tester.tap(target);
  await tester.pumpAndSettle();
  expect(find.byType(TransactionDetailScreen), findsOneWidget);
  expect(find.text('假資料交易 12'), findsOneWidget);

  await tester.pageBack();
  await tester.pumpAndSettle();
  expect(find.byType(TransactionsScreen), findsOneWidget);
  expect(target, findsOneWidget);
  if (expectedDate.isNotEmpty) {
    expect(find.textContaining(expectedDate), findsWidgets);
  }
  if (expectedCategoryId != null) {
    expect(find.textContaining('餐飲'), findsWidgets);
  }
  expect(tester.getTopLeft(target).dy, closeTo(listTop, 0.1));
  expect(_scrollOffset(tester, TransactionsScreen), closeTo(listOffset, 0.1));
  expect(requests, hasLength(1), reason: 'popping detail must keep list state');

  await tester.pageBack();
  await tester.pumpAndSettle();
  expect(find.byType(DashboardScreen), findsOneWidget);
}

void main() {
  testWidgets('一般交易清單點擊仍開啟編輯表單', (tester) async {
    await initializeDateFormatting(appIntlLocaleTag);
    SharedPreferences.setMockInitialValues({});
    await ApiClient.instance.setActiveLedgerId('personal:widget-fixture');
    final requests = <http.Request>[];
    final day = DateTime(_previousMonth().year, _previousMonth().month, 12);
    _installFakeApi(day, requests);
    addTearDown(() async {
      ApiClient.testClientFactory = null;
      await ApiClient.instance.clearActiveLedger();
    });

    await tester.pumpWidget(const MaterialApp(home: TransactionsScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('假資料交易 1'));
    await tester.pumpAndSettle();

    expect(find.byType(TransactionFormScreen), findsOneWidget);
    expect(find.byType(TransactionDetailScreen), findsNothing);
  });

  testWidgets('日期熱力圖到明細逐層返回，保留月份、帳本與捲動狀態', (tester) async {
    final requests = await _openPreviousMonthDashboard(tester);
    final month = _previousMonth();
    final day = DateTime(month.year, month.month, 12);
    final date = _ymd(day);
    final dateCell = find.byKey(ValueKey('dashboard-heatmap-date-$date'));
    await tester.ensureVisible(dateCell);
    await tester.pumpAndSettle();
    final dashboardTop = tester.getTopLeft(dateCell).dy;
    final dashboardOffset = _scrollOffset(tester, DashboardScreen);

    await tester.tap(dateCell);
    await tester.pumpAndSettle();
    expect(find.byType(TransactionsScreen), findsNothing);
    expect(
      find.text(
        trKey('featuresReportsHeatmapCellLabel', {
          'date': date,
          'amount': twd(120),
        }),
      ),
      findsOneWidget,
    );

    await tester.tap(dateCell);
    await tester.pumpAndSettle();
    expect(find.byType(TransactionsScreen), findsOneWidget);
    expect(find.textContaining(date), findsWidgets);
    await _openAndReturnFromDetail(
      tester,
      requests,
      expectedDate: date,
      expectedCategoryId: null,
    );
    expect(find.byType(DashboardScreen), findsOneWidget);
    expect(tester.getTopLeft(dateCell).dy, closeTo(dashboardTop, 0.1));
    expect(
      _scrollOffset(tester, DashboardScreen),
      closeTo(dashboardOffset, 0.1),
    );
    expect(
      find.text('${month.year}-${month.month.toString().padLeft(2, '0')}'),
      findsWidgets,
    );
  });

  testWidgets('日期下鑽的交易明細編輯後重新載入相同篩選清單', (tester) async {
    final requests = await _openPreviousMonthDashboard(tester);
    final month = _previousMonth();
    final date = _ymd(DateTime(month.year, month.month, 12));
    final dateCell = find.byKey(ValueKey('dashboard-heatmap-date-$date'));
    await tester.ensureVisible(dateCell);
    await tester.pumpAndSettle();
    await tester.tap(dateCell);
    await tester.pumpAndSettle();
    await tester.tap(dateCell);
    await tester.pumpAndSettle();

    final target = find.text('假資料交易 12');
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(trKey('commonEdit')));
    await tester.pumpAndSettle();

    final noteField = find.bySemanticsLabel(trKey('mobileLegacyNoteOptional'));
    await tester.enterText(noteField, '編輯後的交易');
    await tester.tap(find.text(trKey('commonSave')));
    await tester.pumpAndSettle();

    expect(find.byType(TransactionsScreen), findsOneWidget);
    expect(find.text('編輯後的交易'), findsOneWidget);
    expect(requests.length, greaterThan(1));
    expect(requests.last.url.queryParameters['dateFrom'], date);
    expect(requests.last.url.queryParameters['dateTo'], date);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(DashboardScreen), findsOneWidget);
  });

  testWidgets('唯讀帳本的首頁下鑽仍可查看交易明細且不提供編輯', (tester) async {
    final requests = await _openPreviousMonthDashboard(tester, readOnly: true);
    final month = _previousMonth();
    final date = _ymd(DateTime(month.year, month.month, 12));
    final dateCell = find.byKey(ValueKey('dashboard-heatmap-date-$date'));
    await tester.ensureVisible(dateCell);
    await tester.pumpAndSettle();
    await tester.tap(dateCell);
    await tester.pumpAndSettle();
    await tester.tap(dateCell);
    await tester.pumpAndSettle();

    final target = find.text('假資料交易 12');
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();

    expect(find.byType(TransactionDetailScreen), findsOneWidget);
    expect(find.text('假資料交易 12'), findsOneWidget);
    expect(find.byTooltip(trKey('commonEdit')), findsNothing);
    expect(requests, hasLength(1));

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(TransactionsScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(DashboardScreen), findsOneWidget);
  });

  testWidgets('分類金額到明細逐層返回，保留帳本、篩選與清單捲動', (tester) async {
    final requests = await _openPreviousMonthDashboard(tester);
    final month = _previousMonth();
    await tester.drag(find.byType(ListView).first, const Offset(0, -600));
    await tester.pumpAndSettle();
    final category = find.textContaining('餐飲');
    expect(
      category,
      findsWidgets,
      reason: tester
          .widgetList<Text>(find.byType(Text))
          .map((widget) => widget.data ?? '')
          .join(' | '),
    );
    await tester.ensureVisible(category);
    await tester.pumpAndSettle();
    final dashboardTop = tester.getTopLeft(category).dy;
    final dashboardOffset = _scrollOffset(tester, DashboardScreen);

    await tester.tap(category);
    await tester.pumpAndSettle();
    expect(find.byType(TransactionsScreen), findsOneWidget);
    expect(find.textContaining('餐飲'), findsWidgets);
    await _openAndReturnFromDetail(
      tester,
      requests,
      expectedDate: '',
      expectedCategoryId: 'food-parent',
      expectedMonth: month,
    );

    expect(tester.getTopLeft(category).dy, closeTo(dashboardTop, 0.1));
    expect(
      _scrollOffset(tester, DashboardScreen),
      closeTo(dashboardOffset, 0.1),
    );
    expect(
      find.text('${month.year}-${month.month.toString().padLeft(2, '0')}'),
      findsWidgets,
    );
  });

  testWidgets('熱力圖中的零消費日期仍可開啟當日交易清單', (tester) async {
    final requests = await _openPreviousMonthDashboard(tester);
    final month = _previousMonth();
    final date = _ymd(DateTime(month.year, month.month, 11));
    final dateCell = find.byKey(ValueKey('dashboard-heatmap-date-$date'));
    await tester.ensureVisible(dateCell);
    await tester.pumpAndSettle();

    await tester.tap(dateCell);
    await tester.pumpAndSettle();
    expect(find.byType(TransactionsScreen), findsNothing);
    expect(
      find.text(
        trKey('featuresReportsHeatmapCellLabel', {
          'date': date,
          'amount': twd(0),
        }),
      ),
      findsOneWidget,
    );

    await tester.tap(dateCell);
    await tester.pumpAndSettle();

    expect(find.byType(TransactionsScreen), findsOneWidget);
    expect(requests, hasLength(1));
    expect(requests.single.url.queryParameters['dateFrom'], date);
    expect(requests.single.url.queryParameters['dateTo'], date);
  });

  testWidgets('首頁近期交易明細顯示實際帳戶名稱並返回首頁', (tester) async {
    await _openPreviousMonthDashboard(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    final recentTransaction = find.widgetWithText(ListTile, '早餐');
    await tester.ensureVisible(recentTransaction);
    await tester.pumpAndSettle();

    await tester.tap(recentTransaction);
    await tester.pumpAndSettle();

    expect(find.byType(TransactionDetailScreen), findsOneWidget);
    expect(find.text('現金'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(DashboardScreen), findsOneWidget);
  });

  testWidgets('首頁查看全部使用目前導覽堆疊並可返回首頁', (tester) async {
    await _openPreviousMonthDashboard(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    final viewAll = find.text(trKey('uxViewAllTransactions'));
    await tester.ensureVisible(viewAll);
    await tester.pumpAndSettle();

    await tester.tap(viewAll);
    await tester.pumpAndSettle();

    expect(find.byType(TransactionsScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(DashboardScreen), findsOneWidget);
  });
}
