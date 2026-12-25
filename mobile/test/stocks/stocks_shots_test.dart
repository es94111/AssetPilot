// 投資區的各種畫面。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/screens/stock_settings_screen.dart';
import 'package:assetpilot/screens/stocks/holding_row.dart';
import 'package:assetpilot/screens/stocks/invest_text.dart';
import 'package:assetpilot/screens/stocks/stock_chart.dart';
import 'package:assetpilot/screens/stocks_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:assetpilot/ui/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart';
import 'invest_fixture.dart';

const _light = Brightness.light;
const _dark = Brightness.dark;
const _wide = Device('padw', TargetPlatform.iOS, Size(1112, 834), 24, 20);
const _flat = Device('flat', TargetPlatform.iOS, Size(852, 393), 0, 21);

typedef _Look = (Device, Brightness, double);

const _every = <_Look>[
  (Device.iphone, _light, 1),
  (Device.iphone, _dark, 1),
  (Device.android, _light, 1),
  (Device.narrow, _light, 1),
  (Device.narrow, _light, 2),
  (Device.tablet, _light, 1),
  (Device.tablet, _dark, 1),
  (_wide, _light, 1),
];
const _some = <_Look>[
  (Device.iphone, _light, 1),
  (Device.android, _dark, 1),
  (Device.narrow, _light, 2),
  (Device.large, _light, 1),
];
const _one = <_Look>[(Device.iphone, _light, 1)];
const _forms = <_Look>[
  (Device.iphone, _light, 1),
  (Device.android, _dark, 1),
  (Device.narrow, _light, 1),
  (Device.narrow, _light, 2),
  (Device.se, _light, 1),
  (_flat, _light, 1),
  (Device.tablet, _light, 1),
];

class _App extends StatelessWidget {
  _App(this.page);

  final Widget page;
  final _navigators = {
    for (final id in apSectionIds) id: GlobalKey<NavigatorState>(),
  };

  @override
  Widget build(BuildContext context) => ApShell(
    selected: 'stocks',
    pinned: const ['transactions', 'stocks'],
    navigators: _navigators,
    pageBuilder: (id) => id == 'stocks' ? page : const SizedBox(),
    onSelected: (_) {},
    onAdd: (_) {},
  );
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final family in ['CupertinoSystemText', 'CupertinoSystemDisplay']) {
      await (FontLoader(family)
            ..addFont(rootBundle.load('assets/fonts/NotoSansTC.ttf')))
          .load();
    }
  });

  Future<void> shots(
    WidgetTester tester,
    String name,
    List<_Look> looks, {
    Widget page = const StocksScreen(),
    Future<void> Function()? act,
  }) async {
    for (final (device, brightness, scale) in looks) {
      await shoot(
        tester,
        name,
        device,
        _App(page),
        brightness: brightness,
        textScale: scale,
        act: () async {
          await settle(tester);
          await act?.call();
          await settle(tester);
        },
      );
    }
  }

  Future<void> tab(WidgetTester tester, String name) async {
    // 每個標籤底下還疊了一份粗體，用來固定寬度。
    final label = find
        .descendant(
          of: find.byType(ApTabs),
          matching: find.text(investText(name)),
        )
        .first;
    await tester.ensureVisible(label);
    await tester.tap(label);
    await settle(tester);
  }

  Future<void> open(WidgetTester tester, String id) async {
    final row = find.byKey(ValueKey(id));
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('invest-holdings')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(row);
    await tester.pump();
    await tester.tap(row);
    await settle(tester);
  }

  /// 往上捲，看下面的內容。
  Future<void> down(WidgetTester tester, double by) async {
    await tester.drag(find.byType(CustomScrollView).last, Offset(0, -by));
    await settle(tester);
  }

  Future<void> tapText(WidgetTester tester, String name) async {
    final target = find.text(investText(name)).hitTestable();
    await tester.tap(target.last);
    await settle(tester);
  }

  testWidgets('持股', (tester) async {
    await InvestServer().install();
    await shots(tester, 'holdings', _every);
    await shots(
      tester,
      'holdings-end',
      _some,
      act: () => down(tester, 2400),
    );
  });

  testWidgets('總報酬的等式與排序', (tester) async {
    await InvestServer().install();
    await shots(
      tester,
      'return',
      _some,
      act: () => tapText(tester, 'TotalReturn'),
    );
    await shots(
      tester,
      'sort',
      _one,
      act: () => tapText(tester, 'MarketValue'),
    );
  });

  testWidgets('個股', (tester) async {
    await InvestServer().install();
    await shots(tester, 'stock', [
      ..._some,
      (Device.iphone, _dark, 1),
      (Device.tablet, _light, 1),
      (_wide, _dark, 1),
    ], act: () => open(tester, '2330'));
    await shots(tester, 'stock-end', _some, act: () async {
      await open(tester, '2330');
      await down(tester, 1500);
    });
    await shots(tester, 'stock-us', _one, act: () => open(tester, 'VOO'));
  });

  testWidgets('按住走勢圖', (tester) async {
    await InvestServer().install();
    await shots(tester, 'chart', _one, act: () async {
      await open(tester, '2330');
      final chart = tester.getRect(find.byType(StockChart));
      final press = await tester.startGesture(chart.center);
      await tester.pump(const Duration(milliseconds: 700));
      await press.moveBy(const Offset(30, 0));
      await tester.pump(const Duration(milliseconds: 300));
      addTearDown(press.up);
    });
  });

  for (final (name, act) in [
    ('buy', 'RecordBuy'),
    ('sell', 'RecordSell'),
    ('gift', 'RecordDividend'),
  ]) {
    testWidgets('表單 $name', (tester) async {
      await InvestServer().install();
      await shots(tester, name, _forms, act: () async {
        await open(tester, '2330');
        final button = find.text(investText(act)).last;
        await tester.ensureVisible(button);
        await tester.pump();
        await tester.tap(button);
        await settle(tester);
        for (final digit in ['2', '0']) {
          await tester.tap(find.text(digit).hitTestable().last);
          await tester.pump();
        }
        final hint = find.byKey(const ValueKey('trade-price'));
        if (hint.evaluate().isNotEmpty) {
          await tester.ensureVisible(hint);
          await tester.pump();
          await tester.tap(hint);
        }
      });
    });
  }

  for (final (name, label) in [
    ('trades', 'Trades'),
    ('dividends', 'Dividends'),
    ('profit', 'ProfitTab'),
    ('plans', 'Plans'),
  ]) {
    testWidgets('分頁 $name', (tester) async {
      await InvestServer().install();
      await shots(tester, name, [
        ..._some,
        (Device.tablet, _light, 1),
      ], act: () => tab(tester, label));
    });
  }

  testWidgets('新增的選單、加股票、定期定額、設定', (tester) async {
    await InvestServer().install();
    Future<void> add() async {
      await tester.tap(find.byIcon(ApIcons.plus).hitTestable().first);
      await settle(tester);
    }

    await shots(tester, 'add', _one, act: add);
    await shots(tester, 'add-stock', _some, act: () async {
      await add();
      await tapText(tester, 'AddOnly');
    });
    await shots(tester, 'add-plan', _some, act: () async {
      await add();
      await tapText(tester, 'AddPlan');
    });
    await shots(tester, 'settings', _some, page: const StockSettingsScreen());
  });

  testWidgets('沒有持股、只有一檔', (tester) async {
    await InvestServer.empty().install();
    await shots(tester, 'none', _some);
    for (final (name, label) in [
      ('none-trades', 'Trades'),
      ('none-dividends', 'Dividends'),
      ('none-profit', 'ProfitTab'),
      ('none-plans', 'Plans'),
    ]) {
      await shots(tester, name, _one, act: () => tab(tester, label));
    }
    await (InvestServer(
      stocks: [demoStocks()[4]],
      sales: [],
      plans: [],
    )).install();
    await shots(tester, 'single', _one);
  });

  testWidgets('三十檔、名稱很長、金額很大', (tester) async {
    await InvestServer(
      stocks: [
        for (var i = 0; i < 30; i++)
          stock(
            '${1101 + i}',
            i == 0 ? '統一全球智慧聯網電動車及儲能電池產業指數股票型基金' : '測試股票 $i',
            i == 0 ? 123456789 : 1000 + i * 137,
            i == 0 ? 1234.55 : 20.5 + i * 3,
            profit: i == 0 ? 123456789 : (i.isEven ? 1234 : -987) * (i + 1),
            dayPercent: i % 3 - 1.2,
          ),
      ],
    ).install();
    await shots(tester, 'many', _some);
    await shots(tester, 'long', _some, act: () => open(tester, '1101'));
  });

  testWidgets('缺股價、缺匯率、股價太舊、下市、賣光、漲跌未知', (tester) async {
    await InvestServer(
      stocks: [
        ...demoStocks().take(3),
        stock('6488', '環球晶', 100, null, dayPercent: null),
        stock('TSM', '台積電 ADR', 10, 231.5, market: 'US', fx: 1),
        stock('1301', '台塑', 1000, 41.35, quoteDate: '2026-12-15'),
        stock('3662', '樂陞', 500, 28.5, delisted: true, dayPercent: null),
        stock('2317', '鴻海', 0, 214.5, realized: 5952),
      ],
    ).install();
    await shots(tester, 'odd', _some);
    await shots(tester, 'odd-day', _one, act: () async {
      await tapText(tester, 'SeePrice');
    });
    for (final id in ['6488', 'TSM', '1301', '3662']) {
      await shots(tester, 'odd-$id', _one, act: () => open(tester, id));
    }
    await shots(tester, 'sold', _one, act: () async {
      await down(tester, 2400);
      await tapText(tester, 'Show');
      await tester.ensureVisible(find.byType(SoldRow));
      await tester.pump();
      await tester.tap(find.byType(SoldRow));
      await settle(tester);
    });
  });

  testWidgets('舊的伺服器', (tester) async {
    await (InvestServer()
          ..summary = {
            'realizedTwd': null,
            'dayChangeTwd': null,
            'dayDate': null,
          })
        .install();
    await shots(tester, 'old', _one);
  });

  testWidgets('唯讀、隱藏金額', (tester) async {
    await InvestServer().install(readOnly: true);
    await shots(tester, 'viewer', _some);
    await shots(tester, 'viewer-stock', _one, act: () => open(tester, '2330'));
    await setAmountsHidden(true);
    addTearDown(() => setAmountsHidden(false));
    await shots(tester, 'hidden', _one);
    await shots(tester, 'hidden-stock', _one, act: () => open(tester, '2330'));
  });

  testWidgets('離線、讀取失敗、讀取中', (tester) async {
    final server = InvestServer()..on = (_) async => reply({'error': 'x'}, 500);
    await server.install();
    await shots(tester, 'failed', _some);
    ConnectivityService.instance.isOnline.value = false;
    await shots(tester, 'offline', _one);
    ConnectivityService.instance.isOnline.value = true;
  });
}
