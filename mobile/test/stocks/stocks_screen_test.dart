// 投資區的操作：從清單到存好一筆，以及唯讀、離線、換帳本、重新整理。
import 'dart:async';
import 'dart:convert';

import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/ledger_changes.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/screens/stocks/holding_row.dart';
import 'package:assetpilot/screens/stocks/invest_models.dart'
    show StockTrade;
import 'package:assetpilot/screens/stocks/invest_text.dart';
import 'package:assetpilot/screens/stocks/allocation_card.dart';
import 'package:assetpilot/screens/stocks/record_page.dart';
import 'package:assetpilot/screens/stocks/record_rows.dart';
import 'package:assetpilot/screens/stocks/trade_filter.dart';
import 'package:assetpilot/screens/stocks_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'invest_fixture.dart';

const _trades = '/api/stock-transactions';

void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> start(WidgetTester tester, {Size size = const Size(393, 852)}) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      // 漲跌顏色改了要換主題，和 app.dart 相同。
      ValueListenableBuilder(
        valueListenable: gainColor,
        builder: (context, gain, _) => MaterialApp(
          theme: buildAssetPilotTheme(Brightness.light, gain: gain),
          home: const StocksScreen(),
        ),
      ),
    );
    await settle(tester);
    // 結束前把計時器跑完。
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.tap(target);
    await settle(tester);
  }

  Finder text(String name, [Map<String, Object?>? vars]) =>
      find.text(investText(name, vars));

  /// 清單捲到才建立列，慢慢捲到看得見為止。
  Future<void> scrollTo(WidgetTester tester, Finder target) =>
      tester.scrollUntilVisible(
        target,
        300,
        scrollable: find.byType(Scrollable).last,
      );

  Future<void> openStock(WidgetTester tester, String id) async {
    await tester.scrollUntilVisible(
      find.byKey(ValueKey(id)),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tap(tester, find.byKey(ValueKey(id)));
  }

  Future<void> type(WidgetTester tester, String digits) async {
    for (final digit in digits.split('')) {
      await tester.tap(find.text(digit).hitTestable().last);
      await tester.pump();
    }
  }

  Finder box(String name) => find.byWidgetPredicate(
    (w) => w is NumberBox && w.label == investText(name),
  );
  final save = find.byKey(const ValueKey('add-save'));

  Future<void> sellForm(WidgetTester tester, String shares) async {
    await openStock(tester, '2330');
    await tap(tester, text('RecordSell'));
    await type(tester, shares);
    await tap(tester, box('PriceEach'));
    await type(tester, '1465');
  }

  testWidgets('賣出：帶好代號，算出手續費、稅、賺賠，存好後清單重讀', (tester) async {
    final server = InvestServer();
    await server.install();
    await start(tester);
    await sellForm(tester, '20');
    expect(find.textContaining('29,188'), findsOneWidget);
    // 先進先出：第一批 1,085 元加上分攤的手續費 30.8。
    expect(find.textContaining('7,457'), findsOneWidget);
    expect(text('AfterShares', {'count': 60}), findsOneWidget);
    await tester.tap(save);
    await settle(tester);
    final body = server.sent('POST', _trades).single;
    expect(body['stockId'], '2330');
    expect([body['type'], body['shares'], body['price']], ['sell', 20, 1465]);
    expect(body['date'], '2026-12-24');
    expect(body['accountId'], 'broker');
    // 沒有自己填的手續費和稅由伺服器算。
    expect(body.containsKey('fee') || body.containsKey('tax'), isFalse);
    expect(find.byType(RecordPage), findsNothing);
    expect(
      text('SavedSell', {'name': '台積電', 'count': '20'}),
      findsOneWidget,
    );
    await scrollTo(tester, text('SoldShares', {'count': '20'}));
    expect(server.to('GET', '/api/stocks').length, 2);
  });

  testWidgets('不能賣超過持股', (tester) async {
    final server = InvestServer();
    await server.install();
    await start(tester);
    await sellForm(tester, '81');
    await tester.tap(save);
    await settle(tester);
    expect(text('TooMany', {'count': '80'}), findsWidgets);
    expect(server.to('POST', _trades), isEmpty);
  });

  testWidgets('價格只在按了建議才帶入，不蓋掉自己填的', (tester) async {
    await InvestServer().install();
    await start(tester);
    await openStock(tester, '2330');
    await tap(tester, text('RecordBuy'));
    num? price() => tester.widget<NumberBox>(box('PriceEach')).input.value;
    expect(price(), isNull);
    await tap(tester, box('PriceEach'));
    await type(tester, '1450');
    await settle(tester);
    expect(price(), 1450);
    await tap(tester, find.byKey(const ValueKey('trade-price')));
    expect(price(), 1465);
  });

  testWidgets('存檔沒收到回應：先查有沒有存到，內容鎖住，不變成兩筆', (tester) async {
    final server = InvestServer();
    await server.install();
    var down = false;
    server.on = (request) async {
      if (request.method == 'POST' && request.url.path == _trades) {
        server.saveTrade(jsonDecode(request.body) as Json);
        down = true;
        return reply({'error': 'timeout'}, 504);
      }
      return down && request.url.path == _trades ? reply({}, 500) : null;
    };
    await start(tester);
    await sellForm(tester, '20');
    await tester.tap(save);
    await settle(tester);
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(text('SaveUnsure'), findsOneWidget);
    expect(save, findsNothing);
    down = false;
    await tester.tap(text('CheckAgain'));
    await settle(tester);
    expect(find.byType(RecordPage), findsNothing);
    expect(server.to('POST', _trades).length, 1);
    expect(server.trades.where((t) => t['type'] == 'sell').length, 2);
  });

  testWidgets('離線：說還沒有存，內容留著，連線後可以再按', (tester) async {
    final server = InvestServer();
    await server.install();
    await start(tester);
    await sellForm(tester, '20');
    ConnectivityService.instance.isOnline.value = false;
    server.on = (request) async => request.method == 'POST'
        ? throw http.ClientException('offline')
        : null;
    await tester.tap(save);
    await settle(tester);
    expect(text('SaveOffline'), findsOneWidget);
    expect(tester.widget<NumberBox>(box('ShareCount')).input.value, 20);
    server.on = null;
    ConnectivityService.instance.isOnline.value = true;
    await tester.tap(save);
    await settle(tester);
    expect(server.trades.where((t) => t['type'] == 'sell').length, 2);
  });

  testWidgets('編輯時別處已經改過，不蓋掉', (tester) async {
    final server = InvestServer();
    await server.install();
    await start(tester);
    await openStock(tester, '2330');
    await scrollTo(tester, text('BoughtShares', {'count': '30'}));
    await tap(tester, text('BoughtShares', {'count': '30'}));
    server.trades.firstWhere((t) => t['id'] == 't9')['price'] = 1100;
    await tap(tester, box('ShareCount'));
    await type(tester, '40');
    await tester.tap(save);
    await settle(tester);
    expect(text('ChangedElsewhere'), findsOneWidget);
    expect(server.to('PUT', '$_trades/t9'), isEmpty);
  });

  testWidgets('刪除前列出是哪一筆，確認後才刪', (tester) async {
    final server = InvestServer();
    await server.install();
    await start(tester);
    await openStock(tester, '2330');
    await scrollTo(tester, text('BoughtShares', {'count': '30'}));
    await tap(tester, text('BoughtShares', {'count': '30'}));
    await tester.tap(find.byIcon(ApIcons.trash2));
    await settle(tester);
    expect(find.textContaining('30 股，每股 1,155'), findsOneWidget);
    expect(server.requests.where((r) => r.method == 'DELETE'), isEmpty);
    await tester.tap(find.text('刪除').last);
    await settle(tester);
    expect(server.to('DELETE', '$_trades/t9').length, 1);
    expect(find.byType(RecordPage), findsNothing);
  });

  testWidgets('唯讀：沒有任何可以改的入口', (tester) async {
    final server = InvestServer();
    await server.install(readOnly: true);
    await start(tester);
    expect(find.byIcon(ApIcons.plus), findsNothing);
    await openStock(tester, '2330');
    for (final name in ['RecordBuy', 'RecordSell', 'RecordDividend']) {
      expect(text(name), findsNothing);
    }
    expect(find.byIcon(ApIcons.ellipsis), findsNothing);
    await scrollTo(tester, text('BoughtShares', {'count': '30'}));
    await tap(tester, text('BoughtShares', {'count': '30'}));
    expect(find.byType(RecordPage), findsNothing);
    expect(server.requests.every((r) => r.method == 'GET'), isTrue);
  });

  testWidgets('比較慢的舊回應不能蓋掉新的', (tester) async {
    final server = InvestServer();
    await server.install();
    await start(tester);
    final slow = Completer<http.Response?>();
    final old = reply(server.portfolio);
    var first = true;
    server.on = (request) async {
      if (request.url.path != '/api/stocks' || !first) return null;
      first = false;
      return slow.future;
    };
    ledgerChanges.value++;
    await settle(tester);
    server.stocks = [stock('2330', '台積電', 10, 1500)];
    ledgerChanges.value++;
    await settle(tester);
    expect(find.byType(HoldingRow), findsOneWidget);
    slow.complete(old);
    await settle(tester);
    expect(find.byType(HoldingRow), findsOneWidget);
  });

  testWidgets('伺服器還在查今天的漲跌時，過幾秒自己補上', (tester) async {
    final server = InvestServer()
      ..summary = {
        'dayChangeTwd': 98765,
        'dayChangeComplete': false,
        'dayChangePending': true,
      };
    await server.install();
    await start(tester);
    int reads() => server.to('GET', '/api/stocks').length;
    expect(text('DayPending'), findsOneWidget);
    expect(find.textContaining('98,765'), findsNothing); // 只有一部分的合計先不寫
    expect(text('NoDayChange'), findsNothing);
    final before = reads();
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(reads(), before + 1);
    expect(text('DayPending'), findsOneWidget);

    server.summary = {'dayChangePending': false};
    await tester.pump(const Duration(seconds: 4));
    await settle(tester);
    expect(text('DayPending'), findsNothing);
    expect(find.textContaining('2,893'), findsWidgets);
    final after = reads();
    await tester.pump(const Duration(minutes: 3));
    expect(reads(), after); // 查好了就不再讀
  });

  testWidgets('一直查不到漲跌時，等一陣子就停，寫清楚少了幾檔', (tester) async {
    final server = InvestServer()
      ..summary = {'dayChangeComplete': false, 'dayChangePending': true};
    server.stocks.first
      ..['dayChange'] = null
      ..['dayChangePercent'] = null
      ..['dayGainTwd'] = null;
    await server.install();
    await start(tester);
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(seconds: 21));
      await settle(tester);
    }
    expect(text('DayPending'), findsNothing);
    expect(text('DayPartial', {'count': 1}), findsOneWidget);
    final reads = server.to('GET', '/api/stocks').length;
    await tester.pump(const Duration(minutes: 3));
    expect(server.to('GET', '/api/stocks').length, reads);
  });

  testWidgets('更新失敗時留著原本的內容，並說沒有更新', (tester) async {
    final server = InvestServer();
    await server.install();
    await start(tester);
    server.on = (_) async => reply({'error': 'x'}, 500);
    ledgerChanges.value++;
    await settle(tester);
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(find.byType(HoldingRow), findsWidgets);
    expect(find.text('再試一次'), findsOneWidget);
  });

  testWidgets('排序和看法記得住', (tester) async {
    await InvestServer().install();
    await start(tester);
    await tap(tester, text('MarketValue').first);
    await tap(tester, text('ReturnRate'));
    expect(
      tester.widget<HoldingRow>(find.byType(HoldingRow).first).stock.symbol,
      '2330',
    );
    await tester.pumpWidget(const SizedBox());
    await start(tester);
    expect(text('ReturnRate'), findsOneWidget);
    expect(
      tester.widget<HoldingRow>(find.byType(HoldingRow).first).stock.symbol,
      '2330',
    );
  });

  testWidgets('隱藏金額時，朗讀也聽不到股數與金額', (tester) async {
    final handle = tester.ensureSemantics();
    await InvestServer().install();
    await setAmountsHidden(true);
    addTearDown(() => setAmountsHidden(false));
    await start(tester);
    for (final secret in ['1,177,168', '355,681', '2,700', '136,322']) {
      expect(find.textContaining(secret), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp(RegExp.escape(secret))),
        findsNothing,
      );
    }
    // 自己買賣的每股價格也是，知道它就算得出成本。
    await tap(tester, find.text(investText('Trades')).first);
    expect(find.textContaining('台積電'), findsWidgets);
    expect(find.textContaining('1,155'), findsNothing);
    handle.dispose();
  });

  testWidgets('漲跌的顏色可以對調，符號不變', (tester) async {
    await InvestServer().install();
    await start(tester);
    addTearDown(() => setGainColor(ApGainColor.red));
    final total = find.descendant(
      of: find.byType(ProfitMoney).first,
      matching: find.byType(ApMoney),
    );
    expect(
      find.descendant(of: total, matching: find.textContaining('+136,322')),
      findsOneWidget,
    );
    Color? color() => tester.widget<ApMoney>(total).color;
    final red = color();
    await setGainColor(ApGainColor.green);
    await settle(tester);
    expect(color(), isNot(red));
  });

  testWidgets('暫停定期定額只送一次，成功後才算數', (tester) async {
    final server = InvestServer();
    await server.install();
    await start(tester);
    await tester.tap(
      find.descendant(of: find.byType(ApTabs), matching: text('Plans')).first,
      warnIfMissed: false,
    );
    await settle(tester);
    final gate = Completer<http.Response?>();
    server.on = (r) => r.method == 'PATCH' ? gate.future : Future.value();
    final toggle = find.byType(ApSwitch).first;
    await tester.tap(toggle);
    await tester.pump();
    await tester.tap(toggle, warnIfMissed: false);
    await tester.pump();
    expect(
      server.requests.where((r) => r.method == 'PATCH').length,
      lessThanOrEqualTo(1),
    );
    server.on = null;
    gate.complete();
    await settle(tester);
    expect(server.plans.where((p) => p['isActive'] == false).length, 2);
  });

  Future<void> openTab(WidgetTester tester, String name) async {
    await tester.tap(
      find.descendant(of: find.byType(ApTabs), matching: text(name)).first,
      warnIfMissed: false,
    );
    await settle(tester);
  }

  /// 畫面上所有的文字，`Text.rich` 也算。三角形是畫的，用 △ 代表。
  String words(WidgetTester tester, Finder inside) => [
    for (final e in find
        .descendant(of: inside, matching: find.byType(RichText))
        .evaluate())
      (e.widget as RichText).text.toPlainText().replaceAll('\uFFFC', '△'),
  ].join(' ');

  testWidgets('損益寫 +金額 ▲百分比，三角形只在百分比前面', (tester) async {
    await InvestServer().install();
    await start(tester);
    final row = words(tester, find.byType(HoldingRow).first);
    expect(row, matches(RegExp(r'[+−][\d,]+ .*△[\d.]+%')));
    expect(row, isNot(matches(RegExp(r'△[\d,]+ '))));
  });

  testWidgets('切換鈕寫「換看現價」，按了看得到現價，再按換回來', (tester) async {
    await InvestServer().install();
    await start(tester);
    final row = find.byKey(const ValueKey('2330'));
    expect(words(tester, row), isNot(contains('1,465')));
    await tap(tester, find.text('換看現價'));
    expect(words(tester, row), contains('1,465'));
    await tap(tester, find.text('換看損益'));
    expect(words(tester, row), isNot(contains('1,465')));
  });

  testWidgets('持股分布：個股、市場、類型，按一檔打開它', (tester) async {
    await InvestServer().install();
    await start(tester);
    final card = find.byType(AllocationCard);
    await scrollTo(tester, card);
    await tap(tester, find.text(trKey('uiInvestSplitMarket')));
    expect(words(tester, card), allOf(contains('台股'), contains('美股')));
    await tap(tester, find.text(trKey('uiInvestSplitType')));
    expect(words(tester, card), contains('ETF'));
    await tap(tester, find.text(trKey('uiInvestSplitStock')));
    await tap(
      tester,
      find.descendant(of: card, matching: find.text('台積電')),
    );
    expect(text('RecordBuy'), findsOneWidget);
  });

  testWidgets('交易分頁：搜尋一直都在，可以選股票和日期，合計分幣別', (tester) async {
    final server = InvestServer();
    await server.install();
    await start(tester);
    await openTab(tester, 'Trades');
    expect(find.byType(ApSearchField), findsOneWidget);
    final sums = find.byType(TradeSums);
    final all = words(tester, sums);
    expect(all, contains('一共 ${server.trades.length} 筆'));
    expect(all, contains('買進（美元）'));
    expect(all, contains(r'US$'));
    // 第一個「買進」是台幣，沒有兩個一樣的名稱。
    expect(RegExp(r'買進(?!（)').allMatches(all).length, 1);
    // 股票代號寫在名稱後面。
    expect(words(tester, find.byType(TradeRow).first), matches(r'\w \w+'));

    await tap(tester, find.byKey(const ValueKey('trades-stock')));
    await tester.tap(find.text('台積電').last);
    await settle(tester);
    final own = server.trades.where((t) => t['stock_id'] == '2330').length;
    expect(words(tester, sums), contains('符合的一共 $own 筆'));
    expect(words(tester, sums), isNot(contains('美元')));

    await tap(tester, find.byKey(const ValueKey('trades-dates')));
    await tester.tap(find.text('2025 年').last);
    await settle(tester);
    final last = server.trades
        .where(
          (t) => t['stock_id'] == '2330' && '${t['date']}'.startsWith('2025'),
        )
        .length;
    if (last > 0) expect(words(tester, sums), contains('符合的一共 $last 筆'));

    await tester.enterText(find.byType(EditableText), '沒有這檔');
    await settle(tester);
    expect(find.text('沒有符合的紀錄'), findsOneWidget);
    await tester.tap(find.text('清除篩選'));
    await settle(tester);
    expect(words(tester, sums), contains('一共 ${server.trades.length} 筆'));
  });

  testWidgets('在交易分頁打的字，換到別頁時搜尋框也看得到', (tester) async {
    await InvestServer().install();
    await start(tester);
    await openTab(tester, 'Trades');
    await tester.enterText(find.byType(EditableText), '2330');
    await settle(tester);
    await openTab(tester, 'Holdings');
    expect(find.byType(ApSearchField), findsOneWidget);
    expect(find.byType(HoldingRow), findsOneWidget);
  });

  testWidgets('沒有股票時，股利分頁先請他加入股票', (tester) async {
    await InvestServer.empty().install();
    await start(tester);
    await openTab(tester, 'Dividends');
    expect(find.text('先加入股票，才能記股利。'), findsOneWidget);
    expect(text('AddStock'), findsOneWidget);
    expect(text('RecordDividend'), findsNothing);
    expect(text('SyncDividends'), findsNothing);
  });

  testWidgets('損益：寫今年多少、一共賣出幾筆', (tester) async {
    final server = InvestServer();
    await server.install();
    await start(tester);
    await openTab(tester, 'ProfitTab');
    expect(find.text('今年'), findsOneWidget);
    expect(find.text('${server.sales.length} 筆'), findsOneWidget);
  });

  testWidgets('定期定額：大字寫 NT\$，停住的用三角形提醒', (tester) async {
    final server = InvestServer();
    server.plans.first
      ..['stopReason'] = 'noPrice'
      ..['stopSince'] = '2026-12-16';
    await server.install();
    await start(tester);
    await openTab(tester, 'Plans');
    expect(find.textContaining(r'NT$', findRichText: true), findsWidgets);
    expect(find.byIcon(ApIcons.triangleAlert), findsWidgets);
  });

  test('買賣合計：幣別分開、台幣在前，費用與稅另外算', () {
    StockTrade row(String type, num shares, num price, String currency) =>
        StockTrade.fromJson({
          'type': type,
          'shares': shares,
          'price': price,
          'fee': 1.5,
          'tax': type == 'sell' ? 3 : 0,
          'currency': currency,
          'date': '2026-12-01',
        });
    expect(
      sumTrades([
        row('buy', 2, 623.89, 'USD'),
        row('buy', 10, 100, 'TWD'),
        row('sell', 5, 100, 'TWD'),
      ]),
      [
        (currency: 'TWD', bought: 1001.5, sold: 495.5, cost: 6),
        (currency: 'USD', bought: 1249.28, sold: 0, cost: 1.5),
      ],
    );
  });
}
