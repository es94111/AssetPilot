// 年度月表在各種裝置與情況下的樣子。平常只檢查不溢出，AP_SHOTS 有給時存圖。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/info_board/info_board_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../reports/report_shell.dart';
import 'board_fixture.dart';

void main() {
  late BoardServer server;
  setUp(() async {
    server = BoardServer([demoBoard()])..start();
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
    'board-$name',
    device,
    const PageShell(InfoBoardScreen()),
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
    await page(tester, 'all', longIos);
    await page(tester, 'all', longIos, brightness: Brightness.dark);
    await page(tester, 'all', longNarrow);
    await page(tester, 'all', longNarrow, textScale: 2);
    await page(tester, 'all', big430);
  });

  testWidgets('平板與橫放', (tester) async {
    Future<void> down() async {
      await tester.drag(
        find.byType(CustomScrollView).last,
        const Offset(0, -420),
      );
      await tester.pump(const Duration(milliseconds: 500));
    }

    await page(tester, 'all', Device.tablet);
    await page(tester, 'all', padWide);
    await page(tester, 'table', Device.tablet, act: down);
    await page(
      tester,
      'table',
      padWide,
      brightness: Brightness.dark,
      act: down,
    );
    await page(tester, 'table', phoneWide, act: down);
  });

  testWidgets('展開、看一列、隱藏金額', (tester) async {
    await page(
      tester,
      'open',
      longIos,
      act: () => tap(tester, find.text(trKey('uiBoardExpand')).first),
    );
    await page(
      tester,
      'row',
      Device.iphone,
      act: () async {
        await tester.drag(
          find.byType(CustomScrollView).last,
          const Offset(0, -700),
        );
        await tester.pump(const Duration(milliseconds: 500));
        await tap(tester, find.text('結餘').hitTestable().last);
      },
    );
    await setAmountsHidden(true);
    addTearDown(() => setAmountsHidden(false));
    await page(tester, 'hidden', longIos);
  });

  testWidgets('不完整、還沒過完的一年、九位數', (tester) async {
    server.boards
      ..clear()
      ..add({
        ...webBoard(),
        'pricesPending': false,
        'missingRates': ['EUR'],
        'unpricedStocks': 2,
        'sections': [
          section('asset', [
            row('銀行', '名稱很長很長的外幣活期存款帳戶', [987654321, 987654321, 999999999]),
          ]),
          section('income', [
            row('薪資', '月薪', [123456789, 0, 123456789]),
          ]),
          section('debt', <Json>[]),
          section('expense', [
            row('居住', '房租', [23456789, 23456789, 23456789]),
          ]),
        ],
      });
    await page(tester, 'big', longIos);
    await page(tester, 'big', longNarrow, textScale: 2);
    server.boards
      ..clear()
      ..add({...webBoard(), 'hasRecordedData': false});
    await page(tester, 'empty', Device.iphone);
    server.down = true;
    await page(
      tester,
      'failed',
      Device.iphone,
      // 連不上時會先自己再試一次，過了才說讀不到。
      act: () => tester.pump(const Duration(seconds: 3)),
    );
  });
}
