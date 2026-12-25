// 報表頁在各種裝置與情況下的樣子。平常只檢查不溢出，AP_SHOTS 有給時存圖。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/reports_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'report_fixture.dart';
import 'report_shell.dart';

void main() {
  late ReportServer server;
  setUp(() => server = ReportServer()..start());

  Future<void> page(
    WidgetTester tester,
    String name,
    Device device, {
    Brightness brightness = Brightness.light,
    double textScale = 1,
    Future<void> Function()? act,
  }) => shoot(
    tester,
    'rep-$name',
    device,
    const PageShell(ReportsScreen()),
    brightness: brightness,
    textScale: textScale,
    act: act,
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('本月', (tester) async {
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
  });

  testWidgets('展開分類、看表格', (tester) async {
    await page(
      tester,
      'open',
      longIos,
      act: () async {
        await tap(tester, find.text('居住').first);
        await tap(tester, find.textContaining('其他 ').first);
        await tap(tester, find.text('看表格').last);
      },
    );
  });

  testWidgets('近 6 個月、今年每日、收入', (tester) async {
    Future<void> pick(String name) async {
      await tap(tester, find.byKey(const ValueKey('report-period')));
      await tap(tester, find.text(name).last);
    }

    await page(tester, 'half', longIos, act: () => pick('近 6 個月'));
    await page(
      tester,
      'year-daily',
      longIos,
      act: () async {
        await pick('今年');
        await tap(tester, find.text('每日'));
      },
    );
    await page(
      tester,
      'income',
      longIos,
      act: () => tap(tester, find.text('收入').first),
    );
    await page(
      tester,
      'period',
      Device.iphone,
      act: () => tap(tester, find.byKey(const ValueKey('report-period'))),
    );
    await page(tester, 'custom', Device.android, act: () => pick('自訂'));
  });

  testWidgets('隱藏金額', (tester) async {
    await setAmountsHidden(true);
    await page(tester, 'hidden', longIos);
  });

  testWidgets('沒有資料、只有一筆', (tester) async {
    server.entries = [];
    await page(tester, 'empty', Device.iphone);
    server.entries = [
      (
        id: 'a',
        date: '2026-12-20',
        type: 'expense',
        amount: 120,
        category: '',
        note: '早餐',
      ),
    ];
    await page(tester, 'single', longIos);
  });

  testWidgets('九位數、二十個分類', (tester) async {
    server.categories = [
      ...planCategories,
      for (var i = 0; i < 20; i++) category('x$i', '名稱很長的自訂分類第 ${i + 1} 種'),
    ];
    server.entries = [
      for (final e in demoEntries())
        (
          id: e.id,
          date: e.date,
          type: e.type,
          amount: e.amount * 9000,
          category: e.category,
          note: e.note,
        ),
      for (var i = 0; i < 20; i++)
        (
          id: 'x$i',
          date: '2026-12-${10 + i % 10}',
          type: 'expense',
          amount: 1000000 + i * 90000,
          category: 'x$i',
          note: '',
        ),
    ];
    await page(tester, 'huge', longNarrow);
    await page(tester, 'huge', longNarrow, textScale: 2);
    await page(
      tester,
      'many',
      longNarrow,
      act: () => tap(tester, find.textContaining(RegExp(r'^其他 \d+ 類')).first),
    );
  });

  testWidgets('讀不到、離線、舊的伺服器', (tester) async {
    server.old = true;
    await page(tester, 'old', longIos);
    server.broken.add('/api/reports');
    await page(tester, 'broken', Device.iphone);
    server.broken.clear();
    server.down = true;
    await page(
      tester,
      'offline',
      Device.android,
      act: () => tester.pump(const Duration(seconds: 6)),
    );
  });

  testWidgets('檢視者', (tester) async {
    await ApiClient.instance.setActiveLedgerId('home', readOnly: true);
    addTearDown(() => ApiClient.instance.setActiveLedgerId('personal:test'));
    await page(tester, 'viewer', longIos);
    server.entries = [];
    await page(tester, 'viewer-empty', Device.iphone);
  });
}
