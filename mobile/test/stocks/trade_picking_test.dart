// 交易分頁的多選刪除：進出多選、選取的範圍、確認視窗、結果、唯讀與換帳本。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/ledger_changes.dart';
import 'package:assetpilot/screens/stocks/invest_text.dart';
import 'package:assetpilot/screens/stocks/record_page.dart';
import 'package:assetpilot/screens/stocks/record_rows.dart';
import 'package:assetpilot/screens/stocks/trade_selection.dart';
import 'package:assetpilot/screens/stocks_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'invest_fixture.dart';

const _list = '/api/stock-transactions', _batch = '$_list/batch-delete';

void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<InvestServer> start(
    WidgetTester tester, {
    InvestServer? server,
    bool readOnly = false,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(393, 2400);
    addTearDown(tester.view.reset);
    server ??= InvestServer();
    await server.install(readOnly: readOnly);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: const StocksScreen(tab: StocksTab.trades),
      ),
    );
    await settle(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
    return server;
  }

  Finder row(String id) => find.byKey(ValueKey(id));
  final select = find.text(trKey('uiTxSelect'));
  final bar = find.byType(TradePickBar);
  final delete = find.descendant(
    of: bar,
    matching: find.text(trKey('commonDelete')),
  );
  Finder picked(int count) =>
      find.text(trKey('uiInvestTradesPicked', {'count': '$count'}));
  Finder title(int count) =>
      find.text(trKey('uiInvestTradesDeleteTitle', {'count': '$count'}));
  final confirm = find.descendant(
    of: find.byType(Dialog),
    matching: find.text(trKey('commonDelete')),
  );

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await settle(tester);
  }

  Future<void> openTab(WidgetTester tester, String name) async {
    final tab = find.descendant(
      of: find.byType(ApTabs),
      matching: find.text(investText(name)),
    );
    await tester.tap(tab.first, warnIfMissed: false);
    await settle(tester);
  }

  testWidgets('長按開始，選到的筆數與合計寫在上面，全部取消就結束', (tester) async {
    await start(tester);
    expect(bar, findsNothing);
    await tester.longPress(row('t9'));
    await settle(tester);
    expect(picked(1), findsOneWidget);
    expect(find.byType(RecordPage), findsNothing);
    await tap(tester, row('t4'));
    await tap(tester, row('t8'));
    expect(picked(3), findsOneWidget);
    expect(find.text('買進 34,706　賣出 33,453'), findsOneWidget);
    expect(find.textContaining(r'買進（美元） US$10,456.02'), findsOneWidget);
    for (final id in ['t9', 't4', 't8']) {
      await tap(tester, row(id));
    }
    expect(bar, findsNothing);
    expect(find.byType(PickMark), findsNothing);
  });

  testWidgets('按「選取」進入，返回鍵先離開多選', (tester) async {
    await start(tester);
    await tap(tester, select);
    expect(find.text(trKey('uiInvestTradesPickNone')), findsOneWidget);
    await tap(tester, delete); // 還沒選，按不動
    expect(find.byType(Dialog), findsNothing);
    await tap(tester, row('t9'));
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(bar, findsNothing);
    expect(find.byType(StocksScreen), findsOneWidget);
    await tap(tester, select);
    expect(picked(1), findsNothing);
    await tap(tester, find.byIcon(ApIcons.x));
    expect(bar, findsNothing);
  });

  testWidgets('選取全部是目前條件的全部，不含股利產生的；換條件就清掉', (tester) async {
    final server = InvestServer();
    server.trades.insert(
      0,
      trade('gift', '2330', 'buy', '2026-09-01', 5, 0, dividendId: 'd4'),
    );
    await start(tester, server: server);
    await tap(tester, select);
    await tap(tester, row('gift'));
    expect(picked(1), findsNothing);
    expect(find.text(investText('FromDividendHint')), findsOneWidget);
    await tap(tester, find.text('選取全部 9 筆'));
    expect(picked(9), findsOneWidget);

    Finder side(String name) => find.descendant(
      of: find.byType(ApSegmented<bool?>),
      matching: find.text(investText(name)),
    );
    await tap(tester, side('Sell').first);
    expect(bar, findsNothing);
    await tap(tester, side('All').first); // 換回來也要重新選
    expect(bar, findsNothing);

    await tester.enterText(find.byType(EditableText), '2317');
    await settle(tester);
    await tap(tester, select);
    await tap(tester, find.text('選取全部 2 筆'));
    expect(picked(2), findsOneWidget);
    await tester.enterText(find.byType(EditableText), '23');
    await settle(tester);
    expect(bar, findsNothing);
  });

  testWidgets('捲出畫面的還選著，重讀後不在的自動移出', (tester) async {
    final server = InvestServer(
      trades: [
        for (var i = 0; i < 120; i++)
          trade('n$i', '2330', 'buy', '2026-08-19', 1, 100 + i),
      ],
    );
    await start(tester, server: server);
    await tester.longPress(row('n0'));
    await settle(tester);
    await tap(tester, row('n1'));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -4000));
    await settle(tester);
    expect(row('n0'), findsNothing);
    expect(picked(2), findsOneWidget);
    server.trades.removeWhere((t) => t['id'] == 'n1');
    ledgerChanges.value++;
    await settle(tester);
    expect(picked(1), findsOneWidget);
  });

  testWidgets('確認視窗寫清楚，取消留著選取；刪好後清單、持股、損益都重讀', (tester) async {
    final server = await start(tester);
    // 先看過其他分頁，才知道有沒有跟著更新。
    for (final tab in ['ProfitTab', 'Trades']) {
      await openTab(tester, tab);
    }
    await tester.longPress(row('t9'));
    await settle(tester);
    await tap(tester, row('t7'));
    await tap(tester, delete);
    expect(title(2), findsOneWidget);
    for (final words in [
      '買進 116,382',
      '刪掉後救不回來。',
      '股數、成本和損益會重新計算。',
      '有一筆不能刪時，全部都不會刪。',
    ]) {
      expect(
        find.descendant(of: find.byType(Dialog), matching: find.text(words)),
        findsOneWidget,
        reason: words,
      );
    }
    await tap(tester, find.text(trKey('uiSettingsNotNow')));
    expect(server.to('POST', _batch), isEmpty);
    expect(picked(2), findsOneWidget);

    int reads(String path) => server.to('GET', path).length;
    final (stocks, sales) = (
      reads('/api/stocks'),
      reads('/api/stock-realized'),
    );
    await tap(tester, delete);
    await tap(tester, confirm);
    expect(server.sent('POST', _batch).single['ids'], ['t9', 't7']);
    expect(find.text('已刪除 2 筆買賣'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(bar, findsNothing);
    expect(row('t9'), findsNothing);
    expect(find.byType(TradeRow), findsNWidgets(7));
    expect(reads('/api/stocks'), stocks + 1);
    expect(reads('/api/stock-realized'), sales + 1);
  });

  testWidgets('不能刪時視窗留著說原因，選取也留著', (tester) async {
    final server = await start(tester);
    server.on = (r) async => r.url.path == _batch
        ? reply({'error': '刪除會造成 2026-06-11 持有量為負'}, 400)
        : null;
    await tester.longPress(row('t1'));
    await settle(tester);
    await tap(tester, row('t9'));
    await tap(tester, delete);
    await tap(tester, confirm);
    expect(find.textContaining('鴻海：選了 1 筆買進'), findsOneWidget);
    expect(find.textContaining('已刪除'), findsNothing);
    await tap(tester, find.text(trKey('uiSettingsNotNow')));
    expect(picked(2), findsOneWidget);
    expect(find.byType(TradeRow), findsNWidgets(9));
  });

  testWidgets('送出中鎖住：不能再按、不能關', (tester) async {
    final server = await start(tester);
    final gate = Completer<http.Response?>();
    server.on = (r) => r.url.path == _batch ? gate.future : Future.value();
    await tester.longPress(row('t9'));
    await settle(tester);
    await tap(tester, delete);
    await tester.tap(confirm);
    await settle(tester);
    await tester.tap(find.byType(ApButton).last, warnIfMissed: false);
    await tester.tapAt(const Offset(5, 5));
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(title(1), findsOneWidget);
    server.on = null;
    gate.complete();
    await settle(tester);
    expect(server.to('POST', _batch).length, 1);
    expect(find.text('已刪除 1 筆買賣'), findsOneWidget);
  });

  testWidgets('刪好以後，刪除以前就在路上的清單不能把它放回來', (tester) async {
    final server = await start(tester);
    final old = reply(server.trades.toList());
    final slow = Completer<http.Response?>();
    var first = true;
    server.on = (r) async {
      if (r.method != 'GET' || r.url.path != _list || !first) return null;
      first = false;
      return slow.future;
    };
    ledgerChanges.value++; // 別的地方改了帳，開始重讀
    await tester.pump(const Duration(milliseconds: 350));
    expect(first, isFalse);
    await tester.longPress(row('t9'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(delete);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(confirm);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(server.to('POST', _batch).length, 1);
    slow.complete(old); // 在下一次重讀開始以前才到
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    expect(row('t9'), findsNothing);
    await settle(tester);
    expect(row('t9'), findsNothing);
    expect(find.byType(TradeRow), findsNWidgets(8));
  });

  testWidgets('檢視者沒有「選取」，長按也不會進入多選', (tester) async {
    await start(tester, readOnly: true);
    expect(select, findsNothing);
    await tester.longPress(row('t9'));
    await settle(tester);
    expect(row('t9'), findsOneWidget);
    expect(bar, findsNothing);
    expect(find.byType(PickMark), findsNothing);
  });

  testWidgets('選到一半變成檢視者，就離開多選', (tester) async {
    await start(tester);
    await tester.longPress(row('t9'));
    await settle(tester);
    await ApiClient.instance.setActiveLedgerId(
      'personal:fixture',
      readOnly: true,
    );
    await settle(tester);
    expect(bar, findsNothing);
  });

  testWidgets('換帳本：選取清掉，讀到新的以前不能選舊的', (tester) async {
    final server = await start(tester);
    await tester.longPress(row('t9'));
    await settle(tester);
    final gate = Completer<http.Response?>();
    server.on = (r) => r.url.path == _list ? gate.future : Future.value();
    await ApiClient.instance.setActiveLedgerId('family');
    await settle(tester);
    expect(bar, findsNothing);
    expect(row('t9'), findsOneWidget); // 還是上一本的內容
    expect(select, findsNothing);
    await tester.longPress(row('t9'));
    // 和點一下相同，打開這一筆。回到清單再看有沒有開始多選。
    await settle(tester);
    expect(find.byType(RecordPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(row('t9'), findsOneWidget);
    expect(bar, findsNothing);
    server.on = null;
    gate.complete();
    ledgerChanges.value++; // App 裡這一頁會整個重建，這裡只重讀
    await settle(tester);
    expect(select, findsOneWidget);
  });

  testWidgets('離開交易分頁，選取不留著', (tester) async {
    await start(tester);
    await tester.longPress(row('t9'));
    await settle(tester);
    for (final tab in ['Holdings', 'Trades']) {
      await openTab(tester, tab);
      expect(bar, findsNothing);
    }
  });

  testWidgets('報讀：聽得出選了哪幾筆；隱藏金額時合計也藏起來', (tester) async {
    final handle = tester.ensureSemantics();
    await start(tester);
    await setAmountsHidden(true);
    addTearDown(() => setAmountsHidden(false));
    await tester.longPress(row('t9'));
    await settle(tester);
    expect(
      tester.getSemantics(row('t9')),
      isSemantics(isSelected: true, isButton: true, hasTapAction: true),
    );
    expect(
      tester.getSemantics(row('t7')),
      isSemantics(isSelected: false, isButton: true, hasTapAction: true),
    );
    await tap(tester, delete);
    expect(find.textContaining('34,706'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('34,706')), findsNothing);
    expect(find.text('買進 $hiddenAmount'), findsWidgets);
    handle.dispose();
  });
}
