// 熱力圖、報表選項在各種裝置下的樣子。平常只檢查不溢出，AP_SHOTS 有給時存圖。
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/reports/report_heatmap_screen.dart';
import 'package:assetpilot/screens/reports_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'report_fixture.dart';
import 'report_shell.dart';

void main() {
  setUp(() => ReportServer().start());

  Future<void> page(
    WidgetTester tester,
    String name,
    Device device, {
    Widget page = const ReportHeatmapScreen(),
    Brightness brightness = Brightness.light,
    double textScale = 1,
    Future<void> Function()? act,
  }) => shoot(
    tester,
    'heat-$name',
    device,
    PageShell(page),
    brightness: brightness,
    textScale: textScale,
    act: act,
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('手機', (tester) async {
    await page(tester, 'year', longIos);
    await page(tester, 'year', longIos, brightness: Brightness.dark);
    await page(tester, 'year', longNarrow);
    await page(tester, 'year', longNarrow, textScale: 2);
  });

  testWidgets('平板與橫放', (tester) async {
    for (final device in [Device.tablet, padWide, phoneWide]) {
      await page(tester, 'year', device);
    }
  });

  testWidgets('選範圍、看表格、隱藏金額', (tester) async {
    await page(
      tester,
      'range',
      Device.iphone,
      act: () => tap(tester, find.text('最近一年')),
    );
    await page(
      tester,
      'table',
      longIos,
      act: () => tap(tester, find.text(trKey('uiAppChartShowTable')).first),
    );
    await page(
      tester,
      'options',
      Device.iphone,
      page: const ReportsScreen(),
      act: () => tap(tester, find.byTooltip(trKey('uxReportOptions'))),
    );
    await setAmountsHidden(true);
    addTearDown(() => setAmountsHidden(false));
    await page(tester, 'hidden', longIos);
  });
}
