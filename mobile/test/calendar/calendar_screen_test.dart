// 行事曆的操作：換日子、換月、週檢視、記在這天、看交易、檢視者、舊的伺服器、入口。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/calendar/calendar_screen.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/plan/plan_screen.dart';
import 'package:assetpilot/screens/stocks_screen.dart';
import 'package:assetpilot/screens/transaction_detail_screen.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'calendar_fixture.dart';

void main() {
  late CalendarServer server;

  setUp(() async {
    server = CalendarServer()..start();
    await ApiClient.instance.setActiveLedgerId('personal:test');
  });

  Future<void> open(
    WidgetTester tester, [
    Widget page = const CalendarScreen(),
  ]) async {
    tester.view
      ..physicalSize = const Size(400, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildAssetPilotTheme(Brightness.light), home: page),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Finder label(String key, [Json vars = const {}]) =>
      find.text(trKey(key, vars));
  Finder day(String date) => find.byKey(ValueKey('day-$date'));
  Finder says(String text) =>
      find.textContaining(text, findRichText: true, skipOffstage: false);
  List<Json> asked() => [
    for (final request in server.to('/api/calendar'))
      request.url.queryParameters,
  ];

  testWidgets('一句話說花了多少，選今天；同一個月換日子不重讀', (tester) async {
    await open(tester);
    expect(asked(), [
      {'date': '2026-12-24', 'view': 'month', 'weekStart': 'monday'},
    ]);
    final month = server.report('expense', '2026-12-01', '2026-12-24');
    expect(
      says('本月花了 ${formatMoney(month['total'] as num)}，收入 68,500'),
      findsOneWidget,
    );
    expect(says('接下來還有 1 筆支出，預計 1,200'), findsOneWidget);
    expect(says('12/24 週四'), findsOneWidget);

    await tap(tester, day('2026-12-18'));
    expect(says('12/18 週五'), findsOneWidget);
    expect(find.text('元大台灣50 股利'), findsOneWidget);
    await tap(tester, day('2026-12-28'));
    expect(label('uiCalendarPlannedTag'), findsOneWidget);
    expect(label('uiCalendarSeeDay'), findsNothing, reason: '那天還沒有交易');
    expect(asked(), hasLength(1));
    await tap(tester, label('uiCoreToday'));
    expect(says('12/24 週四'), findsOneWidget);
    expect(label('uiCoreToday'), findsNothing);
  });

  testWidgets('點股利，打開投資的股利分頁', (tester) async {
    await open(tester);
    await tap(tester, day('2026-12-18'));
    await tester.tap(find.text('元大台灣50 股利'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final stocks = tester.widget<StocksScreen>(find.byType(StocksScreen));
    expect(stocks.tab, StocksTab.dividends);
  });

  testWidgets('按箭頭、左右滑、點別的月份的日子都會換月', (tester) async {
    await open(tester);
    await tap(tester, find.byTooltip(trKey('uiCalendarNextMonth')));
    expect(asked().last['date'], '2027-01-01');
    expect(says('已經排了 1 筆支出，預計 17,800'), findsOneWidget);
    expect(says('2027/1/1 週五'), findsOneWidget);

    await tester.fling(day('2027-01-13'), const Offset(200, 0), 900);
    await tester.pumpAndSettle();
    expect(asked().last['date'], '2026-12-24');
    await tap(tester, day('2026-11-30'));
    expect(asked().last['date'], '2026-11-01');
    expect(says('11/30 週一'), findsOneWidget);
    expect(says('11 月花了'), findsOneWidget);
  });

  testWidgets('週檢視列出每一天的項目', (tester) async {
    await open(tester);
    await tap(tester, label('featuresCalendarWeek'));
    expect(asked().last, {
      'date': '2026-12-24',
      'view': 'week',
      'weekStart': 'monday',
    });
    expect(find.text('12/21–12/27'), findsOneWidget);
    expect(find.text('午餐、全聯'), findsOneWidget);
    expect(says('本週花了'), findsOneWidget);
    await tap(tester, find.byTooltip(trKey('uiCalendarNextWeek')));
    expect(find.text('健身房（預計）'), findsOneWidget);
  });

  testWidgets('記在這天會帶日期；看這天的交易不加別的條件', (tester) async {
    await open(tester);
    await tap(tester, day('2026-12-18'));
    await tap(tester, label('uiCalendarAddHere'));
    final form = tester.widget<TransactionFormScreen>(
      find.byType(TransactionFormScreen),
    );
    expect(form.initialDate, DateTime(2026, 12, 18));
    expect(find.textContaining('12/18'), findsOneWidget);
    Navigator.of(tester.element(find.byType(TransactionFormScreen))).pop();
    await tester.pumpAndSettle();

    await tap(tester, label('uiCalendarSeeDay'));
    final filter = tester
        .widget<TransactionsScreen>(find.byType(TransactionsScreen))
        .initialFilter!;
    expect(filter.from, DateTime(2026, 12, 18));
    expect(filter.to, DateTime(2026, 12, 18));
    expect(filter.type, 'all');
    expect(filter.statsOnly, isFalse, reason: '轉帳與不計入統計的也列在這天');
  });

  testWidgets('點一筆交易看明細，點固定收支到規劃', (tester) async {
    await open(tester);
    await tap(tester, find.text('全聯'));
    final detail = tester.widget<TransactionDetailScreen>(
      find.byType(TransactionDetailScreen),
    );
    expect(detail.transaction.note, '全聯');
    Navigator.of(tester.element(find.byType(TransactionDetailScreen))).pop();
    await tester.pumpAndSettle();
    await tap(tester, day('2026-12-28'));
    await tap(tester, find.text('健身房'));
    expect(
      tester.widget<PlanScreen>(find.byType(PlanScreen)).tab,
      PlanTab.recurring,
    );
  });

  testWidgets('報讀軟體聽得到每一天的內容與選到哪天', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    expect(
      tester.getSemantics(day('2026-12-24')),
      isSemantics(
        label: '12/24 週四 今天，支出 786',
        isSelected: true,
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(day('2026-12-28')),
      isSemantics(label: '12/28 週一，預計 1 筆固定收支 1,200'),
    );
    await setAmountsHidden(true);
    addTearDown(() => setAmountsHidden(false));
    await tester.pumpAndSettle();
    expect(says('786'), findsNothing);
    expect(
      tester.getSemantics(day('2026-12-24')),
      isSemantics(label: '12/24 週四 今天，支出 ${trKey('uiAppAmountHidden')}'),
    );
    semantics.dispose();
  });

  testWidgets('檢視者不能記帳', (tester) async {
    await ApiClient.instance.setActiveLedgerId('personal:test', readOnly: true);
    await open(tester);
    expect(label('uiCalendarAddHere'), findsNothing);
    expect(label('uiCalendarSeeDay'), findsOneWidget);
  });

  testWidgets('舊的伺服器從星期日開始算，缺的那幾天另外補', (tester) async {
    server
      ..sunday = true
      ..entries = [
        (
          id: 'sun',
          date: '2026-12-27',
          type: 'expense',
          amount: 88,
          category: 'out',
          note: '早午餐',
        ),
      ];
    await open(tester);
    expect(asked(), hasLength(1), reason: '這個月頭尾都在回應裡');
    await tap(tester, label('featuresCalendarWeek'));
    expect(asked().last['date'], '2026-12-27');
    expect(find.text('早午餐'), findsOneWidget);
  });

  testWidgets('換到讀不到的月份時不留著別的月份的內容', (tester) async {
    await open(tester);
    server.broken.add('/api/calendar');
    await tap(tester, find.byTooltip(trKey('uiCalendarNextMonth')));
    expect(label('uiAppPlanServer'), findsOneWidget);
    expect(says('本月花了'), findsNothing);
    server.broken.clear();
    await tap(tester, label('uiAppRetry').hitTestable());
    expect(says('已經排了 1 筆支出'), findsOneWidget);
  });

  testWidgets('小螢幕點了日子，會捲到看得見那天的內容', (tester) async {
    await open(tester);
    tester.view.physicalSize = const Size(360, 640);
    await tester.pumpAndSettle();
    await tap(tester, day('2026-12-08'));
    final title = tester.getRect(says('12/8 週二'));
    expect(title.bottom, lessThan(560));
    expect(day('2026-12-08').hitTestable(), findsOneWidget, reason: '選的那格還在');
  });

  testWidgets('首頁「每日消費」的行事曆連結', (tester) async {
    await open(tester, const DashboardScreen(preferenceUserId: 'demo'));
    final link = find.bySemanticsLabel(
      '${trKey('uiAppHomeHeatmap')}，${trKey('uiHomeHeatmapCalendar')}',
    );
    await tester.scrollUntilVisible(
      link,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tap(tester, link);
    expect(find.byType(CalendarScreen), findsOneWidget);
  });

  testWidgets('交易頁的行事曆入口有文字', (tester) async {
    // 整本帳都沒有交易時只有一張大卡，所以要有一筆。
    server.others['/api/transactions'] = (_) => {
      'data': [
        {
          'id': 'one',
          'type': 'expense',
          'date': '2026-12-24',
          'amount': 54,
          'currency': 'TWD',
          'categoryId': 'food',
          'accountId': 'bank',
          'note': '捷運',
        },
      ],
      'total': 1,
      'totalPages': 1,
    };
    await open(tester, const TransactionsScreen());
    await tap(tester, find.text(trKey('featuresCalendarTitle')));
    expect(find.byType(CalendarScreen), findsOneWidget);
  });
}
