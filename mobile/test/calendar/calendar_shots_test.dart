// 行事曆在各種裝置與情況下的樣子。平常只檢查不溢出，AP_SHOTS 有給時存圖。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/calendar/calendar_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../reports/report_shell.dart';
import 'calendar_fixture.dart';

void main() {
  late CalendarServer server;
  setUp(() async {
    server = CalendarServer()..start();
    await ApiClient.instance.setActiveLedgerId('personal:test');
  });

  Future<void> page(
    WidgetTester tester,
    String name,
    Device device, {
    Brightness brightness = Brightness.light,
    double textScale = 1,
    Future<void> Function()? act,
  }) => shoot(
    tester,
    'cal-$name',
    device,
    const PageShell(CalendarScreen()),
    brightness: brightness,
    textScale: textScale,
    act: act,
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  Finder day(String date) => find.byKey(ValueKey('day-$date'));

  testWidgets('月', (tester) async {
    for (final device in [
      Device.iphone,
      Device.android,
      Device.narrow,
      big430,
    ]) {
      await page(tester, 'month', device);
    }
    await page(tester, 'month', longIos);
    await page(tester, 'month', longIos, brightness: Brightness.dark);
    await page(tester, 'month', longNarrow, textScale: 2);
  });

  testWidgets('平板與橫放', (tester) async {
    for (final device in [Device.tablet, padWide, phoneWide]) {
      await page(tester, 'month', device);
    }
    await page(tester, 'month', padWide, brightness: Brightness.dark);
    await page(
      tester,
      'week',
      padWide,
      act: () => tap(tester, find.text('週').last),
    );
  });

  testWidgets('週、別的日子、下個月', (tester) async {
    await page(
      tester,
      'week',
      longIos,
      act: () => tap(tester, find.text('週').last),
    );
    await page(
      tester,
      'week',
      longNarrow,
      textScale: 2,
      act: () => tap(tester, find.text('週').last),
    );
    await page(
      tester,
      'dividend',
      longIos,
      act: () => tap(tester, day('2026-12-18')),
    );
    await page(
      tester,
      'picked',
      Device.narrow,
      act: () => tap(tester, day('2026-12-08')),
    );
    await page(
      tester,
      'planned',
      longIos,
      act: () => tap(tester, day('2026-12-28')),
    );
    await page(
      tester,
      'next',
      longIos,
      act: () async {
        await tap(tester, find.byTooltip('下個月'));
        await tap(tester, day('2027-01-05'));
      },
    );
  });

  testWidgets('隱藏金額', (tester) async {
    await setAmountsHidden(true);
    addTearDown(() => setAmountsHidden(false));
    await page(tester, 'hidden', longIos);
  });

  testWidgets('沒有資料、只有一筆、檢視者', (tester) async {
    server
      ..entries = []
      ..schedule = []
      ..dividends = [];
    await page(tester, 'empty', longIos);
    server.entries = [
      (
        id: 'one',
        date: '2026-12-24',
        type: 'expense',
        amount: 170,
        category: 'out',
        note: '便當',
      ),
    ];
    await page(tester, 'one', longIos);
    server.entries = demoEntries();
    await ApiClient.instance.setActiveLedgerId('personal:test', readOnly: true);
    await page(tester, 'viewer', longIos);
  });

  testWidgets('九位數、到期沒入帳、外幣', (tester) async {
    server
      ..entries = [
        for (final e in demoEntries())
          (
            id: e.id,
            date: e.date,
            type: e.type,
            amount: e.date == '2026-12-24' ? 123456789 : e.amount * 1000,
            category: e.category,
            note: e.note,
          ),
      ]
      ..schedule = [
        planned('a', '2026-12-20', 390, category: 'stream'),
        planned('b', '2026-12-28', 21.5, currency: 'USD', note: '雲端空間'),
        planned('c', '2026-12-30', 1200, note: '健身房'),
      ];
    await page(tester, 'huge', longIos);
    await page(tester, 'huge', longNarrow);
    await page(tester, 'huge', padWide);
  });

  testWidgets('讀取失敗、離線、舊的伺服器', (tester) async {
    server.broken.add('/api/calendar');
    await page(tester, 'broken', Device.iphone);
    server.broken.clear();
    server.sunday = true;
    await page(tester, 'old', longIos);
    server.down = true;
    await page(
      tester,
      'offline',
      Device.android,
      act: () => tester.pump(const Duration(seconds: 6)),
    );
  });
}
