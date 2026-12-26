// 一整年的熱力圖：範圍、格子、換年份、看那天的交易、隱藏金額、舊回應。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/reports/heatmap_source.dart';
import 'package:assetpilot/screens/reports/report_heatmap_screen.dart';
import 'package:assetpilot/screens/reports/report_model.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/charts/year_heatmap.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'report_fixture.dart';

class _SlowServer extends ReportServer {
  /// 這一年的回應先不給。
  String? slowFrom;
  late Completer<void> gate;

  @override
  Future<http.Response> handle(http.Request request) async {
    final reply = await super.handle(request);
    final from = request.url.queryParameters['from'];
    if (from != null && from == slowFrom) await gate.future;
    return reply;
  }
}

void main() {
  test('最近一年到今天為止，從 52 週前的星期一開始', () {
    expect(
      rollingYear('2026-12-15'),
      const ReportRange('2025-12-15', '2026-12-15'),
    );
    expect(rollingYear('2026-12-20').from, '2025-12-15');
  });

  test('可以選的年份跟著今天換', () {
    expect(heatmapYears('2026-12-31'), [2026, 2025, 2024, 2023, 2022]);
    expect(heatmapYears('2027-01-01'), [2027, 2026, 2025, 2024, 2023]);
  });

  test('格子和日期對得上，手機切成幾段、寬螢幕一段', () {
    final from = DateTime.utc(2026), to = DateTime.utc(2026, 12, 31);
    for (final width in [280.0, 361.0, 740.0, 1100.0]) {
      final grid = ApYearGrid(from, to, width, 1);
      expect(grid.days, 365);
      expect(grid.lead, 3, reason: '2026/1/1 是週四');
      expect(grid.blocks, width > 720 ? 1 : greaterThan(1));
      for (var i = 0; i < grid.days; i++) {
        final rect = grid.rect(i);
        expect(grid.indexAt(rect.center), i);
        expect(rect.right, lessThanOrEqualTo(width + .01));
        expect(rect.bottom, lessThanOrEqualTo(grid.height));
      }
      expect(grid.indexAt(const Offset(2, 40)), isNull);
      expect(
        [for (final (_, month) in grid.months) month],
        [for (var month = 1; month <= 12; month++) month],
      );
    }
    expect(
      ApYearGrid(DateTime.utc(2024), DateTime.utc(2024, 12, 31), 300, 1).days,
      366,
    );
  });

  late _SlowServer server;

  Future<void> open(WidgetTester tester, {String currency = 'TWD'}) async {
    await ApiClient.instance.setActiveLedgerId('personal:test');
    tester.view
      ..physicalSize = const Size(400, 2000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() => setAmountsHidden(false));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: ReportHeatmapScreen(currency: currency),
      ),
    );
    await tester.pumpAndSettle();
    // 結束前把計時器跑完。
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
  }

  setUp(() => server = _SlowServer()..start());

  Future<void> choose(WidgetTester tester, String now, String next) async {
    await tester.tap(find.text(now));
    await tester.pumpAndSettle();
    await tester.tap(find.text(next).last);
    await tester.pumpAndSettle();
  }

  /// 圖上那一天的位置。
  Offset at(WidgetTester tester, String date, {int chart = 0}) {
    final map = tester.widget<ApYearHeatmap>(
      find.byType(ApYearHeatmap).at(chart),
    );
    final box = find.descendant(
      of: find.byType(ApYearHeatmap).at(chart),
      matching: find.byWidgetPredicate(
        (w) => w is CustomPaint && '${w.painter}'.contains('YearPainter'),
      ),
    );
    final from = DateTime.parse('${map.from}T00:00:00Z');
    final grid = ApYearGrid(
      from,
      DateTime.parse('${map.to}T00:00:00Z'),
      tester.getSize(box).width,
      1,
    );
    final day = DateTime.parse('${date}T00:00:00Z').difference(from).inDays;
    return tester.getTopLeft(box) + grid.rect(day).center;
  }

  testWidgets('支出與收入各一張，合計用伺服器的', (tester) async {
    await open(tester);
    final sent = [
      for (final request in server.to('/api/reports'))
        request.url.queryParameters,
    ];
    expect(sent, [
      for (final type in ['expense', 'income'])
        {
          'type': type,
          'from': '2025-12-22',
          'to': '2026-12-24',
          'baseCurrency': 'TWD',
        },
    ]);
    for (final (type, words) in [('expense', '天有花錢'), ('income', '天有收入')]) {
      final report = server.report(type, '2025-12-22', '2026-12-24');
      final total = formatMoney(report['total'] as num);
      final days = (report['dailyMap'] as Map).length;
      expect(find.text('合計 $total・$days $words'), findsOneWidget);
    }
  });

  testWidgets('點一天看金額會留著，再看那天的交易', (tester) async {
    await open(tester);
    expect(find.text('最多的是 12/5 週六'), findsOneWidget);
    await tester.tapAt(at(tester, '2026-03-05'));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('3/5 週四'), findsOneWidget);
    final map = server.report('expense', '2026-03-05', '2026-03-05');
    expect(find.text(formatMoney(map['total'] as num)), findsWidgets);
    await tester.tap(find.text(trKey('uiHomeHeatmapOpen')).first);
    await tester.pumpAndSettle();
    final query = server.to('/api/transactions').last.url.queryParameters;
    expect(query, {
      ...query,
      'type': 'expense',
      'dateFrom': '2026-03-05',
      'dateTo': '2026-03-05',
      'includedInStats': '1',
    });
  });

  testWidgets('換年份：今年只到今天，沒有紀錄的年份說清楚', (tester) async {
    await open(tester);
    await choose(tester, '最近一年', '2026 年');
    expect(
      server.to('/api/reports').last.url.queryParameters['to'],
      '2026-12-24',
    );
    await choose(tester, '2026 年', '2022 年');
    expect(
      server.to('/api/reports').last.url.queryParameters['to'],
      '2022-12-31',
    );
    expect(find.text(trKey('uiChartNoSpendYet')), findsOneWidget);
    expect(find.text(trKey('uiChartNoIncomeYet')), findsOneWidget);
  });

  testWidgets('換年份時，比較慢的舊回應不能蓋掉新的', (tester) async {
    await open(tester);
    server
      ..gate = Completer()
      ..slowFrom = '2025-01-01';
    await choose(tester, '最近一年', '2025 年');
    await choose(tester, '2025 年', '2026 年');
    server.gate.complete();
    await tester.pumpAndSettle();
    final map = tester.widget<ApYearHeatmap>(find.byType(ApYearHeatmap).first);
    expect(map.from, '2026-01-01');
  });

  testWidgets('看表格列出每一天，新的在前', (tester) async {
    await open(tester);
    await tester.tap(find.text(trKey('uiAppChartShowTable')).first);
    await tester.pumpAndSettle();
    expect(find.text('2026/12/24'), findsOneWidget);
  });

  testWidgets('隱藏金額時圖、表格與報讀都沒有數字', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    await setAmountsHidden(true);
    await tester.pumpAndSettle();
    await tester.tap(find.text(trKey('uiAppChartShowTable')).first);
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'\d,\d{3}')), findsNothing);
    expect(find.bySemanticsLabel(RegExp(r'\d,\d{3}')), findsNothing);
    expect(find.bySemanticsLabel(RegExp('^有收入的日子')), findsOneWidget);
    handle.dispose();
  });
}
