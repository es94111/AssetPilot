// 投資績效在各種裝置與情況下的樣子。平常只檢查不溢出，AP_SHOTS 有給時存圖。
import 'package:assetpilot/screens/stocks_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../reports/report_shell.dart';
import 'invest_fixture.dart';
import 'performance_fixture.dart';

void main() {
  Json Function(Map<String, String> query)? answer;

  Future<void> page(
    WidgetTester tester,
    String name,
    Device device, {
    Brightness brightness = Brightness.light,
    double textScale = 1,
    InvestServer? server,
    Future<void> Function()? act,
  }) async {
    server ??= InvestServer();
    server.on = (request) async {
      if (request.url.path != '/api/stock-performance') return null;
      final query = request.url.queryParameters;
      return reply(
        answer?.call(query) ??
            demoReport(
              market: query['market']!,
              base: query['baseCurrency'] ?? '',
            ),
      );
    };
    await server.install();
    await shoot(
      tester,
      'perf-$name',
      device,
      const PageShell(StocksScreen(tab: StocksTab.performance)),
      brightness: brightness,
      textScale: textScale,
      act: () async {
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 150));
        }
        await act?.call();
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 150));
        }
      },
    );
  }

  setUp(() => answer = null);

  testWidgets('手機', (tester) async {
    await page(tester, 'all', longIos);
    await page(tester, 'all', longIos, brightness: Brightness.dark);
    await page(tester, 'all', longNarrow);
    await page(tester, 'all', longNarrow, textScale: 2);
  });

  testWidgets('平板與橫放', (tester) async {
    for (final device in [Device.tablet, padWide, phoneWide]) {
      await page(tester, 'all', device);
    }
  });

  testWidgets('美股換算、隱藏金額、資料不足', (tester) async {
    await page(tester, 'us', longIos, act: () => tester.tap(find.text('美股')));
    await setAmountsHidden(true);
    addTearDown(() => setAmountsHidden(false));
    await page(tester, 'hidden', longIos);
    await setAmountsHidden(false);
    answer = (_) => {
      ...demoReport(),
      'xirr': {'status': 'no-convergence', 'rate': null},
      'twr': {'status': 'incomplete', 'twr': null},
      'benchmark': {
        'available': false,
        'meta': {'symbol': '0050'},
        'reason': 'fetch-failed',
      },
      'trend': <Json>[],
      'flows': <Json>[],
      'missingPrices': [
        for (var day = 1; day <= 7; day++)
          {'symbol': '2330', 'date': '2026-03-0$day'},
      ],
      'fx': {'status': 'unavailable', 'baseCurrency': 'EUR', 'summary': null},
    };
    await page(tester, 'missing', longIos);
    await page(tester, 'empty', Device.iphone, server: InvestServer.empty());
  });
}
