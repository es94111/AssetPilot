// 多選刪除買賣的各種畫面。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'dart:async';

import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/stocks/trade_selection.dart';
import 'package:assetpilot/screens/stocks_screen.dart';
import 'package:assetpilot/ui/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart';
import 'invest_fixture.dart';

const _light = Brightness.light, _dark = Brightness.dark;
const _wide = Device('padw', TargetPlatform.iOS, Size(1112, 834), 24, 20);
const _flat = Device('flat', TargetPlatform.iOS, Size(852, 393), 0, 21);
const _looks = <(Device, Brightness, double)>[
  (Device.iphone, _light, 1),
  (Device.android, _dark, 1),
  (Device.narrow, _light, 2),
  (Device.tablet, _light, 1),
];

class _App extends StatelessWidget {
  _App();

  final _navigators = {
    for (final id in apSectionIds) id: GlobalKey<NavigatorState>(),
  };

  @override
  Widget build(BuildContext context) => ApShell(
    selected: 'stocks',
    pinned: const ['transactions', 'stocks'],
    navigators: _navigators,
    pageBuilder: (id) => id == 'stocks'
        ? const StocksScreen(tab: StocksTab.trades)
        : const SizedBox(),
    onSelected: (_) {},
    onAdd: (_) {},
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final family in ['CupertinoSystemText', 'CupertinoSystemDisplay']) {
      await (FontLoader(
        family,
      )..addFont(rootBundle.load('assets/fonts/NotoSansTC.ttf'))).load();
    }
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> shots(
    WidgetTester tester,
    String name,
    Future<void> Function() act, [
    List<(Device, Brightness, double)> more = const [],
  ]) async {
    for (final (device, brightness, scale) in [..._looks, ...more]) {
      await shoot(
        tester,
        'batch-$name',
        device,
        _App(),
        brightness: brightness,
        textScale: scale,
        act: () async {
          await settle(tester);
          await act();
          await settle(tester);
        },
      );
    }
  }

  Finder row(String id) => find.byKey(ValueKey(id));
  Future<void> pick(WidgetTester tester, List<String> ids) async {
    for (final id in ids) {
      if (row(id).evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          row(id),
          120,
          scrollable: find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
      }
      await tester.ensureVisible(row(id));
      await tester.pump();
      id == ids.first
          ? await tester.longPress(row(id))
          : await tester.tap(row(id));
      await settle(tester);
    }
  }

  Future<void> press(WidgetTester tester, {bool confirm = false}) async {
    await tester.tap(
      find.descendant(
        of: find.byType(confirm ? Dialog : TradePickBar),
        matching: find.text(trKey('commonDelete')),
      ),
    );
    await settle(tester);
  }

  testWidgets('交易分頁與多選', (tester) async {
    final server = InvestServer();
    server.trades.insert(
      0,
      trade('gift', '2330', 'buy', '2026-08-25', 5, 0, dividendId: 'd4'),
    );
    await server.install();
    await shots(tester, 'list', () async {});
    await shots(tester, 'start', () async {
      await tester.tap(find.text(trKey('uiTxSelect')));
    });
    await shots(tester, 'picked', () => pick(tester, ['t9', 't8', 't4']), [
      (Device.iphone, _dark, 1),
      (Device.narrow, _light, 1),
      (Device.tablet, _dark, 1),
      (_wide, _light, 1),
      (_flat, _light, 1),
    ]);
  });

  testWidgets('確認、送出中、不能刪', (tester) async {
    final server = InvestServer();
    await server.install();
    Future<void> ask() async {
      await pick(tester, ['t9', 't4', 't1']);
      await press(tester);
    }

    await shots(tester, 'confirm', ask, [(_flat, _light, 1)]);
    final gate = Completer<http.Response?>();
    server.on = (r) =>
        r.url.path.endsWith('/batch-delete') ? gate.future : Future.value();
    await shots(tester, 'busy', () async {
      await ask();
      await press(tester, confirm: true);
    });
    server.on = (r) async => r.url.path.endsWith('/batch-delete')
        ? reply({'error': '刪除會造成 2026-06-11 持有量為負'}, 400)
        : null;
    await shots(tester, 'refused', () async {
      await ask();
      await press(tester, confirm: true);
    }, [(Device.iphone, _dark, 1), (_flat, _light, 1)]);
  });
}
