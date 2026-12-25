import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/stock_settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() => ApiClient.testClientFactory = null);

  testWidgets('股票設定頁的台股現價保留小數', (tester) async {
    ApiClient.testClientFactory = () => MockClient((request) async {
      final Object body = switch (request.url.path) {
        '/api/stocks' => {
          'stocks': [
            {
              'id': 's',
              'symbol': '2884',
              'name': '玉山金',
              'market': 'TW',
              'currency': 'TWD',
              'currentPrice': 22.85,
            },
          ],
        },
        '/api/accounts' || '/api/stock-recurring' => <Object>[],
        _ => <String, Object>{},
      };
      return http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    await tester.pumpWidget(const MaterialApp(home: StockSettingsScreen()));
    await tester.pumpAndSettle();
    final status = find.text(
      trKey('featuresStocksSettingsStockStatusTitle'),
    );
    await tester.scrollUntilVisible(status, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(status);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('玉山金'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('22.85'), findsOneWidget);
  });
}
