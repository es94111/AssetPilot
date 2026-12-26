// 報表頁的操作：換期間、收入、展開分類、看交易的條件、先記到未來的帳、檢視者、
// 舊的伺服器、讀不到時的說明。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/info_board/info_board_screen.dart';
import 'package:assetpilot/screens/report_schedule_screen.dart';
import 'package:assetpilot/screens/reports/report_categories.dart';
import 'package:assetpilot/screens/reports/report_heatmap_screen.dart';
import 'package:assetpilot/screens/reports_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'report_fixture.dart';

void main() {
  late ReportServer server;

  setUp(() async {
    server = ReportServer()..start();
    await ApiClient.instance.setActiveLedgerId('personal:test');
  });

  Future<void> open(WidgetTester tester, {DateTimeRange? range}) async {
    tester.view
      ..physicalSize = const Size(400, 2600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: ReportsScreen(initialRange: range),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Finder label(String key, [Json vars = const {}]) =>
      find.text(trKey(key, vars));
  String conclusion(WidgetTester tester) => tester
      .widget<Text>(
        find.descendant(
          of: find.byKey(const ValueKey('report-conclusion')),
          matching: find.byType(Text),
        ),
      )
      .data!;
  Future<void> pick(WidgetTester tester, String key) async {
    await tap(tester, find.byKey(const ValueKey('report-period')));
    await tap(tester, label(key).last);
  }

  Map<String, String> last(String path) =>
      server.to(path).last.url.queryParameters;

  testWidgets('本月和上月同期比，說出多多少、主要是哪一類', (tester) async {
    await open(tester);
    expect(last('/api/reports'), {
      'type': 'expense',
      'from': '2026-12-01',
      'to': '2026-12-31',
      'baseCurrency': 'TWD',
      'compare': '1',
    });
    final now = server.report('expense', '2026-12-01', '2026-12-24');
    final before = server.report('expense', '2026-11-01', '2026-11-24');
    final more = formatMoney((now['total'] as num) - (before['total'] as num));
    expect(conclusion(tester), '比上月同期多花 $more，主要是居住');
    expect(
      label('uiReportsBasis', {'now': '12/1–12/24', 'before': '11/1–11/24'}),
      findsOneWidget,
    );
  });

  testWidgets('近 3 個月比到月底，往前一段再回來', (tester) async {
    await open(tester);
    await pick(tester, 'uiReportsPeriodLast3');
    expect(last('/api/reports')['from'], '2026-10-01');
    expect(last('/api/reports')['to'], '2026-12-31');
    expect(conclusion(tester), startsWith('比前 3 個月同期'));
    expect(label('uiReportsTrendExpenseMonth'), findsOneWidget);
    await tap(tester, find.byTooltip(trKey('uiReportsPrevious')));
    expect(find.text('7/1–9/30'), findsOneWidget);
    expect(conclusion(tester), startsWith('比前 3 個月'));
    await tap(tester, find.byTooltip(trKey('uiReportsNext')));
    expect(label('uiReportsPeriodLast3'), findsOneWidget);
  });

  testWidgets('首頁帶來的上個月', (tester) async {
    await open(
      tester,
      range: DateTimeRange(
        start: DateTime(2026, 11),
        end: DateTime(2026, 11, 30),
      ),
    );
    expect(label('uiReportsPeriodLastMonth'), findsOneWidget);
    expect(last('/api/reports')['to'], '2026-11-30');
    expect(conclusion(tester), startsWith('比 10 月'));
  });

  testWidgets('展開分類，再看對應的交易', (tester) async {
    await open(tester);
    await tap(tester, find.text('餐飲').first);
    await tap(tester, label('uiReportsDirect', {'name': '餐飲'}));
    expect(last('/api/transactions'), {
      ...last('/api/transactions'),
      'type': 'expense',
      'categoryId': 'food',
      'categorySource': 'report',
      'categoryMatch': 'exact',
      'includedInStats': '1',
      'dateFrom': '2026-12-01',
      'dateTo': '2026-12-31',
    });
  });

  testWidgets('只有一個子分類時直接看交易，不用再展開', (tester) async {
    await open(tester);
    await tap(tester, find.textContaining('線上課程', findRichText: true).first);
    final query = last('/api/transactions');
    expect(query['categoryId'], 'course');
    expect(query.containsKey('categoryMatch'), isFalse);
  });

  testWidgets('看最多的那一天', (tester) async {
    await open(tester);
    await tap(tester, label('uiHomeHeatmapOpen'));
    final query = last('/api/transactions');
    expect((query['dateFrom'], query['dateTo']), ('2026-12-05', '2026-12-05'));
    expect(query.containsKey('categorySource'), isFalse);
  });

  testWidgets('收入', (tester) async {
    await open(tester);
    await tap(tester, label('featuresCommonIncome'));
    expect(last('/api/reports')['type'], 'income');
    expect(conclusion(tester), '和上月同期一樣');
    expect(label('uiReportsIncomeTitle'), findsOneWidget);
  });

  testWidgets('自訂期間裡先記到未來的帳，不拿來和前一段比', (tester) async {
    server.entries.add((
      id: 'later',
      date: '2026-12-30',
      type: 'expense',
      amount: 90000,
      category: 'shop',
      note: '',
    ));
    await open(
      tester,
      range: DateTimeRange(
        start: DateTime(2026, 12, 11),
        end: DateTime(2026, 12, 31),
      ),
    );
    // 整段一次，只到今天的一次。
    expect(
      [for (final r in server.to('/api/reports')) r.url.queryParameters['to']],
      ['2026-12-31', '2026-12-24'],
    );
    expect(conclusion(tester), isNot(contains('購物')));
    expect(
      label('uiReportsBasis', {'now': '12/11–12/24', 'before': '11/27–12/10'}),
      findsOneWidget,
    );
  });

  testWidgets('先記到月底的帳和首頁一樣算進合計，但不拿來和前一段比', (tester) async {
    server.entries.add((
      id: 'later',
      date: '2026-12-30',
      type: 'expense',
      amount: 90000,
      category: 'shop',
      note: '',
    ));
    await open(tester);
    for (final (period, from) in [
      (null, '2026-12-01'),
      ('uiReportsPeriodLast3', '2026-10-01'),
    ]) {
      if (period != null) await pick(tester, period);
      expect(
        tester
            .widget<ApMoney>(find.byKey(const ValueKey('report-total')))
            .value,
        server.report('expense', from, '2026-12-31')['total'],
      );
      expect(conclusion(tester), isNot(contains('購物')));
    }
  });

  testWidgets('舊的伺服器沒有比較：只有合計，不說前一段沒有紀錄', (tester) async {
    server.old = true;
    await open(tester);
    expect(find.byKey(const ValueKey('report-conclusion')), findsNothing);
    expect(label('uiReportsNothingBefore'), findsNothing);
    expect(label('uiReportsAverageExpense'), findsOneWidget);
    expect(label('uiHomeSpendingTitle'), findsOneWidget);
  });

  testWidgets('沒有前一段的紀錄', (tester) async {
    server.entries.removeWhere((e) => e.date.compareTo('2026-12') < 0);
    await open(tester);
    expect(label('uiReportsNothingBefore'), findsOneWidget);
  });

  testWidgets('沒有資料時可以記一筆；檢視者不行', (tester) async {
    server.entries = [];
    await open(tester);
    expect(label('uiReportsNoneExpense'), findsOneWidget);
    expect(label('uiHomeWelcomeAdd'), findsOneWidget);
    await ApiClient.instance.setActiveLedgerId('personal:test', readOnly: true);
    await tester.pumpAndSettle();
    expect(label('uiHomeWelcomeAdd'), findsNothing);
    await tap(tester, label('uiReportsSeeLonger'));
    expect(last('/api/reports')['from'], '2026-07-01');
  });

  testWidgets('換條件讀不到時，不留著舊的數字', (tester) async {
    await open(tester);
    server.broken.add('/api/reports');
    await tap(tester, label('featuresCommonIncome'));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('report-total')), findsNothing);
    expect(label('uiAppPlanServer'), findsOneWidget);
    server.broken.clear();
    await tap(tester, label('uiAppRetry'));
    expect(conclusion(tester), '和上月同期一樣');
  });

  testWidgets('隱藏金額時句子裡也看不到', (tester) async {
    await open(tester);
    await setAmountsHidden(true);
    await tester.pumpAndSettle();
    expect(conclusion(tester), '比上月同期多花 $hiddenAmount，主要是居住');
    expect(find.textContaining(RegExp(r'\d,\d{3}')), findsNothing);
  });

  testWidgets('打開寄送設定', (tester) async {
    server.others['/api/user/report-schedules'] = (_) => <Object>[];
    await open(tester);
    await tap(tester, label('uiReportsSchedule'));
    expect(find.byType(ReportScheduleScreen), findsOneWidget);
  });

  testWidgets('花在哪裡：有合計，也能看表格，每一類都列出來', (tester) async {
    await open(tester);
    final report = server.report('expense', '2026-12-01', '2026-12-31');
    expect(
      tester
          .widget<ApMoney>(
            find.byKey(const ValueKey('report-categories-total')),
          )
          .value,
      report['total'],
    );
    final card = find.byType(ReportCategories);
    await tap(
      tester,
      find.descendant(of: card, matching: label('uiChartShowTable')),
    );
    expect(
      find.descendant(of: card, matching: label('uiChartShare')),
      findsOneWidget,
    );
    await tap(
      tester,
      find.descendant(of: card, matching: label('uiChartShowChart')),
    );
    expect(
      find.descendant(of: card, matching: label('uiChartShare')),
      findsNothing,
    );
  });

  testWidgets('結論寫的子分類，在「其他」那一列看得到，展開就找得到', (tester) async {
    server.categories = [
      ...server.categories,
      {
        'id': 'gift',
        'name': '禮金/紅包',
        'parentId': 'other',
        'type': 'expense',
        'color': '',
      },
    ];
    server.entries.add((
      id: 'g1',
      date: '2026-12-10',
      type: 'expense',
      amount: 66000,
      category: 'gift',
      note: '',
    ));
    await open(tester);
    expect(conclusion(tester), endsWith('主要是禮金/紅包'));
    final card = find.byType(ReportCategories);
    final row = find.descendant(
      of: card,
      matching: find.textContaining('禮金/紅包', findRichText: true),
    );
    expect(row, findsOneWidget);
    expect(tester.widget<RichText>(row).text.toPlainText(), startsWith('其他'));
    await tap(tester, row);
    expect(
      find.descendant(of: card, matching: find.text('禮金/紅包')),
      findsOneWidget,
    );
  });

  testWidgets('頁尾打開 App 裡的熱力圖與年度月表', (tester) async {
    await open(tester);
    for (final (key, page) in [
      ('uiAppReportsHeatmap', ReportHeatmapScreen),
      ('uiAppReportsBoard', InfoBoardScreen),
    ]) {
      await tester.ensureVisible(label(key));
      await tester.tap(label(key));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(page), findsOneWidget);
      Navigator.of(tester.element(find.byType(page))).pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }
  });
}
