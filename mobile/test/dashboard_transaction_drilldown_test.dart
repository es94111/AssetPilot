import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/transaction_detail_screen.dart';
import 'package:assetpilot/screens/transactions/tx_filter.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/charts/charts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'home/fixture.dart';

const _ledger = 'personal:widget-fixture';

/// 示範資料的上個月。
final _month = DateTime(2026, 11);

String _ymd(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

/// 篩選標籤上寫的日期。
String _chipDate(DateTime day) =>
    const TxFilter().withDates(day, day).dateLabel(DateTime.now())!;

/// 比分兩欄的寬度窄，明細會是另一頁。
void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(690, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

FakeHomeServer _server() {
  final rows = [
    for (var index = 1; index <= 20; index++)
      {
        'id': 'fixture-$index',
        'type': 'expense',
        'date': '2026-11-12',
        'amount': 100 + index,
        'categoryId': 'food-child',
        'accountId': 'cash',
        'note': '假資料交易 $index',
      },
  ];
  final server = FakeHomeServer();
  server.past
    ..['categories'] = [
      {
        'categoryId': 'food-parent',
        'name': '餐飲',
        'color': '#AA4455',
        'amount': 120,
        'previous': 100,
      },
    ]
    ..['recent'] = [
      {
        'id': 'home-recent',
        'type': 'expense',
        'date': '2026-11-12',
        'amount': 120,
        'currency': 'TWD',
        'categoryId': 'food-child',
        'categoryName': '早餐',
        'parentCategoryName': '餐飲',
        'accountId': 'cash',
        'accountName': '現金',
        'note': '首頁最近交易',
      },
    ];
  (server.past['daily'] as List)[10] = 0;
  Object? inLedger(http.Request request, Object? body) {
    expect(request.headers[ApiClient.ledgerHeader], _ledger);
    return body;
  }

  server.others.addAll({
    '/api/transactions': (request) =>
        inLedger(request, {'data': rows, 'totalPages': 1}),
    '/api/transactions/fixture-12': (request) {
      if (request.method == 'GET') return rows[11];
      expect(request.method, 'PUT');
      rows[11]['note'] = (jsonDecode(request.body) as Map)['note'] as String;
      return {'ok': true};
    },
    '/api/transactions/fixture-1': (_) => rows.first,
    '/api/transactions/fixture-1/attachments': (_) => <Object>[],
    '/api/transactions/fixture-12/attachments': (_) => <Object>[],
    '/api/categories': (_) => [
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
    ],
    '/api/accounts': (request) => inLedger(request, [
      {
        'id': 'cash',
        'name': '現金',
        'type': 'cash',
        'balance': 10000,
        'currency': 'TWD',
      },
    ]),
  });
  return server;
}

/// 每日消費裡的某一天。
Finder _day(int day) =>
    find.descendant(of: find.byType(ApHeatmap), matching: find.text('$day'));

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

Future<FakeHomeServer> _openPreviousMonthDashboard(
  WidgetTester tester, {
  bool readOnly = false,
}) async {
  _phone(tester);
  await initializeDateFormatting(appIntlLocaleTag);
  final server = _server()..install();
  await ApiClient.instance.setActiveLedgerId(_ledger, readOnly: readOnly);

  await tester.pumpWidget(
    MaterialApp(
      theme: buildAssetPilotTheme(Brightness.light),
      home: const DashboardScreen(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip(trKey('dashboardFiltersPreviousMonth')));
  await tester.pumpAndSettle();
  return server;
}

Future<void> _show(WidgetTester tester, Finder target) async {
  // 放在畫面中間，才不會躲在固定的頂欄後面。
  await Scrollable.ensureVisible(tester.element(target), alignment: .5);
  await tester.pumpAndSettle();
}

/// 第一下看數字，第二下打開那天的交易。
Future<void> _openDay(WidgetTester tester, int day) async {
  await _show(tester, _day(day));
  await tester.tap(_day(day));
  await tester.pumpAndSettle();
  expect(find.byType(TransactionsScreen), findsNothing);
  await tester.tap(_day(day));
  await tester.pumpAndSettle();
  expect(find.byType(TransactionsScreen), findsOneWidget);
}

Future<void> _openRow(WidgetTester tester, Finder target) async {
  // 清單捲到才建立列，要慢慢捲到看得見為止。
  await tester.dragUntilVisible(
    target,
    find.byType(CustomScrollView).last,
    const Offset(0, -150),
  );
  await tester.pumpAndSettle();
  await _show(tester, target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _openAndReturnFromDetail(
  WidgetTester tester,
  FakeHomeServer server, {
  required String expectedDate,
  required String? expectedCategoryId,
  DateTime? expectedMonth,
}) async {
  expect(server.to('/api/transactions'), hasLength(1));
  final query = server.to('/api/transactions').single.url.queryParameters;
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
  // 清單捲到才建立列，要慢慢捲到看得見為止。
  await tester.dragUntilVisible(
    target,
    find.byType(CustomScrollView).last,
    const Offset(0, -150),
  );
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
    expect(
      find.textContaining(_chipDate(DateTime.parse(expectedDate))),
      findsWidgets,
    );
  }
  if (expectedCategoryId != null) {
    expect(find.textContaining('餐飲', skipOffstage: false), findsWidgets);
  }
  expect(tester.getTopLeft(target).dy, closeTo(listTop, 0.1));
  expect(_scrollOffset(tester, TransactionsScreen), closeTo(listOffset, 0.1));
  expect(
    server.to('/api/transactions'),
    hasLength(1),
    reason: 'popping detail must keep list state',
  );

  await tester.pageBack();
  await tester.pumpAndSettle();
  expect(find.byType(DashboardScreen), findsOneWidget);
}

void main() {
  testWidgets('一般交易清單點擊開啟明細，不直接進編輯', (tester) async {
    _phone(tester);
    await initializeDateFormatting(appIntlLocaleTag);
    _server().install();
    await ApiClient.instance.setActiveLedgerId(_ledger);

    await tester.pumpWidget(const MaterialApp(home: TransactionsScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('假資料交易 1'));
    await tester.pumpAndSettle();

    expect(find.byType(TransactionDetailScreen), findsOneWidget);
    expect(find.text(trKey('uiAppTxEdit')), findsOneWidget);
  });

  testWidgets('每日消費到明細逐層返回，保留月份、帳本與捲動狀態', (tester) async {
    final server = await _openPreviousMonthDashboard(tester);
    await _show(tester, _day(12));
    final top = tester.getTopLeft(_day(12)).dy;
    final offset = _scrollOffset(tester, DashboardScreen);

    await _openDay(tester, 12);
    await _openAndReturnFromDetail(
      tester,
      server,
      expectedDate: '2026-11-12',
      expectedCategoryId: null,
    );
    expect(tester.getTopLeft(_day(12)).dy, closeTo(top, 0.1));
    expect(_scrollOffset(tester, DashboardScreen), closeTo(offset, 0.1));
    // 月份在最上面，捲回去看。
    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, 5000),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(trKey('uiRouteMonthBalance', {'month': 11})),
      findsOneWidget,
    );
  });

  testWidgets('日期下鑽的交易明細編輯後重新載入相同篩選清單', (tester) async {
    final server = await _openPreviousMonthDashboard(tester);
    await _openDay(tester, 12);
    await _openRow(tester, find.text('假資料交易 12'));
    await tester.tap(find.text(trKey('uiAppTxEdit')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('add-note')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '編輯後的交易');
    await tester.tap(find.text(trKey('uiAppDone')));
    await tester.pumpAndSettle();
    final homeReads = server.to('/api/home').length;
    await tester.tap(find.text(trKey('uiAddSaveEdit')));
    await tester.pumpAndSettle();
    // 首頁等 300 毫秒，把連續的修改合成一次讀取。
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    // 存好之後留在明細，返回才是清單。
    expect(find.byType(TransactionDetailScreen), findsOneWidget);
    expect(find.text('編輯後的交易'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(TransactionsScreen), findsOneWidget);
    expect(find.text('編輯後的交易'), findsOneWidget);
    final requests = server.to('/api/transactions');
    expect(requests.length, greaterThan(1));
    expect(requests.last.url.queryParameters['dateFrom'], '2026-11-12');
    expect(requests.last.url.queryParameters['dateTo'], '2026-11-12');

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(DashboardScreen), findsOneWidget);
    expect(
      server.to('/api/home').length,
      greaterThan(homeReads),
      reason: '改了交易，首頁要重讀',
    );
    expect([
      for (final request in server.to('/api/home').skip(homeReads))
        request.url.queryParameters['yearMonth'],
    ], contains('2026-11'));
  });

  testWidgets('唯讀帳本的首頁下鑽仍可查看交易明細且不提供編輯', (tester) async {
    final server = await _openPreviousMonthDashboard(tester, readOnly: true);
    expect(find.text(trKey('uiAppHomeReadOnly')), findsOneWidget);
    await _openDay(tester, 12);
    await _openRow(tester, find.text('假資料交易 12'));

    expect(find.byType(TransactionDetailScreen), findsOneWidget);
    expect(find.text('假資料交易 12'), findsOneWidget);
    expect(find.text(trKey('uiAppTxEdit')), findsNothing);
    expect(server.to('/api/transactions'), hasLength(1));

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(DashboardScreen), findsOneWidget);
  });

  testWidgets('分類金額到明細逐層返回，保留帳本、篩選與清單捲動', (tester) async {
    final server = await _openPreviousMonthDashboard(tester);
    final category = find.text('餐飲');
    await _show(tester, category);
    final top = tester.getTopLeft(category).dy;
    final offset = _scrollOffset(tester, DashboardScreen);

    await tester.tap(category);
    await tester.pumpAndSettle();
    expect(find.byType(TransactionsScreen), findsOneWidget);
    expect(find.textContaining('餐飲'), findsWidgets);
    await _openAndReturnFromDetail(
      tester,
      server,
      expectedDate: '',
      expectedCategoryId: 'food-parent',
      expectedMonth: _month,
    );

    expect(tester.getTopLeft(category).dy, closeTo(top, 0.1));
    expect(_scrollOffset(tester, DashboardScreen), closeTo(offset, 0.1));
  });

  testWidgets('每日消費中沒花錢的日子仍可開啟當日交易清單', (tester) async {
    final server = await _openPreviousMonthDashboard(tester);
    await _openDay(tester, 11);
    final query = server.to('/api/transactions').single.url.queryParameters;
    expect(query['dateFrom'], '2026-11-11');
    expect(query['dateTo'], '2026-11-11');
  });

  testWidgets('首頁最近交易明細顯示實際帳戶名稱並返回首頁', (tester) async {
    await _openPreviousMonthDashboard(tester);
    final recent = find.text('首頁最近交易');
    await _show(tester, recent);
    await tester.tap(recent);
    await tester.pumpAndSettle();

    expect(find.byType(TransactionDetailScreen), findsOneWidget);
    expect(find.text('現金'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(DashboardScreen), findsOneWidget);
  });

  testWidgets('首頁「全部」與搜尋打開交易頁，返回還在首頁', (tester) async {
    await _openPreviousMonthDashboard(tester);
    for (final open in [
      find.text(trKey('uiHomeRecentAll')),
      find.byTooltip(trKey('uiAppHomeSearch')),
    ]) {
      await _show(tester, open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.byType(TransactionsScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(DashboardScreen), findsOneWidget);
    }
  });
}
