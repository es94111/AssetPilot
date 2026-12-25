// 帳戶讀不到時，買賣、股利、定期定額都不能存成沒有帳戶；讀到後再按一次就存得進去。
import 'package:assetpilot/screens/stocks/dividend_form_screen.dart';
import 'package:assetpilot/screens/stocks/invest_models.dart' hide Json;
import 'package:assetpilot/screens/stocks/invest_text.dart';
import 'package:assetpilot/screens/stocks/plan_form_screen.dart';
import 'package:assetpilot/screens/stocks/record_page.dart';
import 'package:assetpilot/screens/stocks/trade_form_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'invest_fixture.dart';

void main() {
  final save = find.byKey(const ValueKey('add-save'));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> open(WidgetTester tester, Widget form) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(393, 852);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildAssetPilotTheme(Brightness.light), home: form),
    );
    await settle(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
  }

  Future<void> fill(WidgetTester tester, String label, String digits) async {
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is NumberBox && w.label == investText(label),
      ),
    );
    await tester.pump();
    for (final digit in digits.split('')) {
      await tester.tap(find.text(digit).hitTestable().last);
      await tester.pump();
    }
  }

  /// 帳戶讀不到時按存，確認沒有送出；帳戶回來後再按，回傳送出的內容。
  Future<Json> blockedThenSaved(
    WidgetTester tester,
    InvestServer server,
    String path,
  ) async {
    await tester.tap(save);
    await settle(tester);
    expect(find.text(investText('RecordsNeeded')), findsOneWidget);
    expect(server.to('POST', path), isEmpty);
    server.on = null;
    await tester.tap(save);
    await settle(tester);
    return server.sent('POST', path).single;
  }

  Future<InvestServer> unread() async {
    final server = InvestServer();
    await server.install();
    server.on = (r) async => r.method == 'GET' && r.url.path == '/api/accounts'
        ? reply({'error': '伺服器忙碌'}, 500)
        : null;
    return server;
  }

  final tsmc = Holding.fromJson(
    demoStocks().firstWhere((s) => s['id'] == '2330'),
  );

  testWidgets('買進', (tester) async {
    final server = await unread();
    await open(tester, TradeFormScreen(stocks: [tsmc], stock: tsmc));
    await fill(tester, 'ShareCount', '10');
    await fill(tester, 'PriceEach', '1465');
    final body = await blockedThenSaved(
      tester,
      server,
      '/api/stock-transactions',
    );
    expect(body['accountId'], 'broker');
  });

  testWidgets('股利：不怪使用者沒選帳戶', (tester) async {
    final server = await unread();
    await open(tester, DividendFormScreen(stocks: [tsmc], stock: tsmc));
    await fill(tester, 'CashDividend', '500');
    final body = await blockedThenSaved(tester, server, '/api/stock-dividends');
    expect(body['accountId'], isNotEmpty);
  });

  testWidgets('定期定額', (tester) async {
    final server = await unread();
    await open(tester, PlanFormScreen(stocks: [tsmc], stock: tsmc));
    await fill(tester, 'PlanAmount', '5000');
    final body = await blockedThenSaved(tester, server, '/api/stock-recurring');
    expect(body['accountId'], 'broker');
  });
}
