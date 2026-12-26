// 匯出檔案的共用流程，和報表的基準幣別。
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/platform/file_exchange.dart';
import 'package:assetpilot/screens/reports/export_file.dart';
import 'package:assetpilot/screens/reports/report_currency.dart';
import 'package:assetpilot/screens/reports_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'report_fixture.dart';

/// 換算成美元時都除以 32；沒有歐元的匯率。
class _RateServer extends ReportServer {
  @override
  Future<http.Response> handle(http.Request request) async {
    final code = request.url.queryParameters['baseCurrency'];
    if (request.url.path != '/api/reports' || code == 'TWD') {
      return super.handle(request);
    }
    requests.add(request);
    if (code == 'EUR') {
      return reply({
        'error': '無法取得 EUR 匯率，請先於匯率設定新增',
        'code': 'RateUnavailable',
        'baseCurrency': 'EUR',
      }, 400);
    }
    final query = request.url.queryParameters;
    final report = this.report(query['type']!, query['from']!, query['to']!);
    num usd(num value) => (value / 32 * 100).round() / 100;
    return reply({
      ...report,
      'total': usd(report['total'] as num),
      'dailyMap': {
        for (final MapEntry(:key, :value)
            in (report['dailyMap'] as Map).entries)
          key: usd(value as num),
      },
      'categoryBreakdown': [
        for (final row in report['categoryBreakdown'] as List)
          {...row as Json, 'total': usd(row['total'] as num)},
      ],
      'currency': {
        'baseCurrency': 'USD',
        'rateToBase': '32',
        'source': 'manual',
        'fetchedAt': '2026-12-24T09:00:00Z',
      },
      'availableCurrencies': ['EUR', 'TWD', 'USD'],
      'comparison': null,
    });
  }

  @override
  Json report(String type, String from, String to) => {
    ...super.report(type, from, to),
    'availableCurrencies': ['EUR', 'TWD', 'USD'],
  };
}

void main() {
  group('匯出', () {
    late FakeFileExchange exchange;
    late Directory folder;

    setUp(() {
      exchange = FakeFileExchange();
      FileExchange.instance = exchange;
      folder = Directory.systemTemp.createTempSync('export');
      addTearDown(() => folder.deleteSync(recursive: true));
    });

    Future<void> run(
      WidgetTester tester,
      Future<DownloadedFile> Function() download,
    ) async {
      var finished = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAssetPilotTheme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => exportFile(
                  context,
                  download: download,
                  types: const ['csv'],
                ).whenComplete(() => finished = true),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      // 真的在讀寫檔案，做完才往下，電腦忙的時候會比較久。
      for (var i = 0; i < 500 && !finished; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(finished, isTrue);
      await tester.pump(const Duration(milliseconds: 400));
    }

    File write(List<int> bytes) =>
        File('${folder.path}/a')..writeAsBytesSync(bytes);

    // BOM，加上開頭是公式字元、已經補了單引號的一格。
    const bytes = [0xef, 0xbb, 0xbf, 0x27, 0x3d, 0x31, 0x2b, 0x31, 0x0d, 0x0a];

    testWidgets('內容一個位元都不改，用伺服器給的檔名', (tester) async {
      await run(
        tester,
        () async => (
          file: write(bytes),
          name: 'reports-20261224.csv',
          mime: 'text/csv; charset=utf-8',
        ),
      );
      final saved = exchange.saved.single;
      expect(saved.name, 'reports-20261224.csv');
      expect(saved.bytes, bytes);
      expect(find.text(trKey('uiInvestListExported')), findsOneWidget);
    });

    testWidgets('自己取消時不說匯出好了', (tester) async {
      exchange.saves = false;
      await run(
        tester,
        () async => (file: write(bytes), name: 'a.csv', mime: 'text/csv'),
      );
      expect(find.text(trKey('uiInvestListExported')), findsNothing);
    });

    testWidgets('收到網頁時不當成檔案，也不留在手機裡', (tester) async {
      final file = write(bytes);
      await run(
        tester,
        () async => (file: file, name: 'a.csv', mime: 'text/html'),
      );
      expect(exchange.saved, isEmpty);
      expect(file.existsSync(), isFalse);
      expect(find.text(trKey('uiInvestListExportFailed')), findsOneWidget);
    });

    testWidgets('連不上時說沒有匯出', (tester) async {
      await run(tester, () async => throw ApiException(0, 'x'));
      expect(find.text(trKey('uiInvestListExportOffline')), findsOneWidget);
    });
  });

  test('台幣在最前面，其他照字母，目前選的一定在裡面', () {
    expect(currencyOptions(['USD', 'EUR', 'TWD'], 'JPY'), [
      'TWD',
      'EUR',
      'JPY',
      'USD',
    ]);
  });

  group('基準幣別', () {
    Future<void> open(WidgetTester tester, {bool readOnly = false}) async {
      _RateServer().start();
      await ApiClient.instance.setActiveLedgerId(
        'personal:test',
        readOnly: readOnly,
      );
      tester.view
        ..physicalSize = const Size(400, 2600)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAssetPilotTheme(Brightness.light),
          home: const ReportsScreen(),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> pick(WidgetTester tester, String now, String next) async {
      await tester.tap(find.byTooltip(trKey('uxReportOptions')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(now).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(next).last);
      await tester.pumpAndSettle();
    }

    testWidgets('換成美元：每個金額都換，寫出匯率來源與時間', (tester) async {
      await open(tester);
      expect(find.byKey(const ValueKey('report-rate')), findsNothing);
      await pick(tester, 'TWD', 'USD');
      expect(
        tester
            .widget<ApMoney>(find.byKey(const ValueKey('report-total')))
            .currency,
        'USD',
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('report-categories-total')),
          matching: find.textContaining(r'US$', findRichText: true),
        ),
        findsOneWidget,
      );
      final rate = tester
          .widget<Text>(
            find.descendant(
              of: find.byType(ReportRateNote),
              matching: find.byType(Text),
            ),
          )
          .data!;
      expect(rate, startsWith('以 USD 計算。匯率來源：手動輸入匯率（2026/12/24 '));
    });

    testWidgets('沒有匯率時不說伺服器壞了，可以改用台幣看', (tester) async {
      await open(tester);
      await pick(tester, 'TWD', 'EUR');
      expect(
        find.text(trKey('uiReportsNoRateTitle', {'currency': 'EUR'})),
        findsOneWidget,
      );
      expect(find.text(trKey('uiReportsNoRateSetRate')), findsOneWidget);
      await tester.tap(find.text(trKey('uiReportsNoRateUseTwd')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('report-total')), findsOneWidget);
    });

    testWidgets('檢視者不能設定匯率，請擁有者設定', (tester) async {
      await open(tester, readOnly: true);
      await pick(tester, 'TWD', 'EUR');
      expect(find.text(trKey('uiReportsNoRateViewer')), findsOneWidget);
      expect(find.text(trKey('uiReportsNoRateSetRate')), findsNothing);
    });
  });
}
