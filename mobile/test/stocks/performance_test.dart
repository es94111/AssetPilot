// 投資績效：算法和網頁同一組數字，畫面的期間、市場、換算、說明與舊回應。
import 'dart:async';

import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/reports/report_model.dart';
import 'package:assetpilot/screens/stocks/performance/report.dart';
import 'package:assetpilot/screens/stocks_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'invest_fixture.dart';
import 'performance_fixture.dart';

const _today = '2026-12-24';

PerformanceReport _report([Json more = const {}]) =>
    PerformanceReport.fromJson(webReport(more));

void main() {
  group('算法', () {
    test('先說比大盤多或少幾個百分點；沒有大盤時只說賺賠', () {
      expect(_report().verdict, (kind: VerdictKind.less, value: 3.2));
      Json benchmark(Object? difference, {bool available = true}) => {
        'benchmark': {
          'available': available,
          'meta': {'symbol': '0050'},
          'reason': available ? null : 'fetch-failed',
          'difference': difference,
        },
      };
      expect(_report(benchmark('0.0004')).verdict.kind, VerdictKind.same);
      expect(_report(benchmark(null, available: false)).verdict, (
        kind: VerdictKind.alone,
        value: 200,
      ));
      expect(
        _report({
          ...benchmark(null, available: false),
          'summary': {'totalGain': null},
        }).verdict.kind,
        VerdictKind.unknown,
      );
      expect(ratioPercent(null), isNull);
      expect(
        () => PerformanceReport.fromJson('<h1>維護中</h1>'),
        throwsFormatException,
      );
    });

    test('兩條線最後的差距就是這段期間的賺賠', () {
      final report = _report();
      expect(report.values.last! - report.paidIn.last!, 200);
      expect(report.values.first! - report.paidIn.first!, 0);
      expect(report.paidInExact, isTrue);
      expect(
        _report({
          'summary': {'startValue': null},
        }).paidInExact,
        isFalse,
      );
    });

    test('期間照帳本的今天算，超過三年的不送出去', () {
      expect(
        performanceRange(PerformancePeriod.y1, _today),
        const ReportRange('2025-12-24', _today),
      );
      expect(
        performanceRange(PerformancePeriod.ytd, '2027-01-01'),
        const ReportRange('2027-01-01', '2027-01-01'),
      );
      expect(
        checkRange(const ReportRange('2026-02-01', '2026-01-01')),
        RangeProblem.reversed,
      );
      expect(checkRange(const ReportRange('2023-12-24', _today)), isNull);
      expect(
        checkRange(const ReportRange('2023-12-23', _today)),
        RangeProblem.long,
      );
    });
  });

  group('畫面', () {
    late InvestServer server;
    late Future<http.Response?> Function(http.Request) answer;

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    setUp(() {
      server = InvestServer();
      answer = (request) async {
        final query = request.url.queryParameters;
        return reply(
          demoReport(
            market: query['market']!,
            base: query['baseCurrency'] ?? '',
          ),
        );
      };
    });

    Future<void> open(WidgetTester tester, {bool readOnly = false}) async {
      server.on = (request) async =>
          request.url.path == '/api/stock-performance' ? answer(request) : null;
      await server.install(readOnly: readOnly);
      tester.view
        ..physicalSize = const Size(400, 6000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(() => setAmountsHidden(false));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAssetPilotTheme(Brightness.light),
          home: const StocksScreen(tab: StocksTab.performance),
        ),
      );
      await settle(tester);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 10));
      });
    }

    Future<void> tap(WidgetTester tester, Finder target) async {
      await tester.tap(target);
      await settle(tester);
    }

    Map<String, String> last() =>
        server.to('GET', '/api/stock-performance').last.url.queryParameters;
    Finder inside(String key, String text) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.textContaining(text, findRichText: true),
    );

    testWidgets('近一年和 0050 比，每個數字都照伺服器', (tester) async {
      await open(tester);
      expect(last(), {'market': 'TW', 'from': '2025-12-24', 'to': _today});
      expect(inside('performance-verdict', '比 0050 多賺'), findsOneWidget);
      expect(inside('performance-verdict', '31.8 個百分點'), findsOneWidget);
      expect(find.text('你 +71.55%，0050 +39.78%'), findsOneWidget);
      for (final percent in ['71.55%', '51.32%', '39.78%']) {
        expect(inside('performance-rates', percent), findsOneWidget);
      }
      for (final amount in [
        '+230,561',
        '+205,684',
        '+5,952',
        '+18,925',
        '946',
        '169,835',
        '505,538',
        '128,439',
        '+377,099',
        '777,495',
      ]) {
        expect(inside('performance-breakdown', amount), findsOneWidget);
      }
    });

    testWidgets('換期間、換成美股與幣別', (tester) async {
      await open(tester);
      await tap(tester, find.text('3月'));
      expect(last()['from'], '2026-09-25');
      expect(find.text('近 3 個月'), findsWidgets);
      await tap(tester, find.text('美股'));
      expect(last()['market'], 'US');
      expect(last()['from'], '2026-09-25');
      expect(inside('performance-verdict', 'SPY'), findsWidgets);
      await tap(tester, find.text(trKey('uiInvestPerfNoConvert')));
      await tap(tester, find.text('JPY').last);
      expect(last()['baseCurrency'], 'JPY');
      expect(inside('performance-breakdown', '約當 JPY'), findsOneWidget);
      expect(inside('performance-breakdown', '+¥230,561'), findsOneWidget);
    });

    testWidgets('換期間時，比較慢的舊回應不能蓋掉新的', (tester) async {
      final slow = Completer<http.Response>();
      final normal = answer;
      answer = (request) => request.url.queryParameters['from'] == '2026-11-24'
          ? slow.future
          : normal(request);
      await open(tester);
      await tap(tester, find.text('1月'));
      await tap(tester, find.text('6月'));
      expect(find.text('近 6 個月'), findsWidgets);
      slow.complete(
        reply({
          ...demoReport(),
          'summary': {'totalGain': '1'},
        }),
      );
      await settle(tester);
      expect(find.text('近 6 個月'), findsWidgets);
      expect(inside('performance-breakdown', '+230,561'), findsOneWidget);
    });

    testWidgets('錢的進出先看六筆，再看全部；刪掉的股票寫代號', (tester) async {
      await open(tester);
      expect(find.text('9999'), findsWidgets);
      expect(find.text(trKey('uiInvestPerfIn')), findsWidgets);
      final few = find.text('9999').evaluate().length;
      await tap(tester, find.text('看全部 35 筆'));
      expect(find.text('9999').evaluate().length, greaterThan(few));
      expect(find.text(trKey('uiInvestRecordLess')), findsOneWidget);
    });

    testWidgets('缺收盤價、查不到大盤、算不出來時都說清楚', (tester) async {
      answer = (_) async => reply({
        ...demoReport(),
        'xirr': {'status': 'no-convergence', 'rate': null},
        'twr': {'status': 'incomplete', 'twr': '0.1'},
        'benchmark': {
          'available': false,
          'meta': {'symbol': '0050'},
          'reason': 'fetch-failed',
          'return': null,
          'difference': null,
        },
        'missingPrices': [
          for (var day = 1; day <= 7; day++)
            {'symbol': '2330', 'date': '2026-03-0$day'},
        ],
        'fx': {'status': 'unavailable', 'baseCurrency': 'EUR', 'summary': null},
      });
      await open(tester);
      expect(find.text('總共賺了'), findsOneWidget);
      expect(
        find.text(trKey('uiInvestPerfBenchmarkFailed', {'symbol': '0050'})),
        findsOneWidget,
      );
      expect(find.text(trKey('uiInvestPerfIncomplete')), findsOneWidget);
      expect(find.text(trKey('uiInvestPerfXirrMissing')), findsOneWidget);
      expect(
        find.text(trKey('uiInvestPerfNoFx', {'currency': 'EUR'})),
        findsOneWidget,
      );
      expect(inside('performance-missing', '2330（2026/03/05）'), findsOneWidget);
      expect(inside('performance-missing', '等 7 筆'), findsOneWidget);
    });

    testWidgets('隱藏金額時沒有金額，百分比照常', (tester) async {
      await open(tester);
      await setAmountsHidden(true);
      await settle(tester);
      final texts = [
        for (final text in tester.widgetList<Text>(find.byType(Text)))
          '${text.data ?? text.textSpan?.toPlainText()} ${text.semanticsLabel}',
      ].join('\n');
      expect(texts, isNot(matches(RegExp(r'\d,\d{3}|\d 萬'))));
      expect(texts, contains('71.55%'));
    });

    testWidgets('自訂期間最多三年', (tester) async {
      await open(tester);
      await tap(tester, find.text('3年'));
      await tap(tester, find.text('自訂'));
      expect(find.text(trKey('uiInvestPerfCustomHint')), findsOneWidget);
      await tap(tester, find.text(trKey('uiInvestPerfApply')));
      // 還是同樣的日子，只是改叫自訂。
      expect(last()['from'], '2023-12-25');
      expect(find.text('2023/12/25–12/24'), findsWidgets);
    });

    testWidgets('沒有股票時不查績效；檢視者不教他加股票', (tester) async {
      server = InvestServer.empty();
      await open(tester);
      expect(server.to('GET', '/api/stock-performance'), isEmpty);
      expect(find.text(trKey('uiInvestPerfEmpty')), findsOneWidget);
      await tap(tester, find.text(trKey('uiInvestDivToHoldings')));
      expect(find.text(trKey('uiInvestPerfEmpty')), findsNothing);
    });

    testWidgets('檢視者看得到績效，沒有股票時只說還沒有', (tester) async {
      server = InvestServer.empty();
      await open(tester, readOnly: true);
      expect(find.text(trKey('uiInvestPerfEmpty')), findsOneWidget);
      expect(find.text(trKey('uiInvestPerfEmptyHint')), findsNothing);
      expect(find.text(trKey('uiInvestDivToHoldings')), findsNothing);
    });

    testWidgets('伺服器還沒有績效時，說要先更新伺服器', (tester) async {
      answer = (_) async => http.Response('<h1>404</h1>', 404);
      await open(tester);
      expect(find.text(trKey('uiAppOldServerTitle')), findsOneWidget);
    });

    testWidgets('讀不到、收到的不是績效時可以再試', (tester) async {
      final normal = answer;
      answer = (_) async => reply({'maintenance': true});
      await open(tester);
      expect(find.text(trKey('uiAppRetry')), findsOneWidget);
      answer = normal;
      await tap(tester, find.text(trKey('uiAppRetry')));
      expect(inside('performance-verdict', '比 0050 多賺'), findsOneWidget);
    });
  });
}
