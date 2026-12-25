// 匯率：列出、新增、修改、刪除、自動更新。
import 'package:assetpilot/screens/accounts/accounts_store.dart';
import 'package:assetpilot/screens/accounts/rate_sheet.dart';
import 'package:assetpilot/screens/accounts/rates_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart' show loadAppFonts;
import 'fixture.dart';

void main() {
  setUpAll(loadAppFonts);

  Future<void> open(
    WidgetTester tester,
    AccountServer server, {
    bool readOnly = false,
  }) async {
    // 帳戶用到美元、歐元與港幣；歐元完全沒有匯率，港幣有內建的。
    server
      ..accounts = [
        for (final code in ['USD', 'EUR', 'HKD'])
          account(code, code, 'cash', 100, {'currency': code}),
      ]
      ..missingRates = const ['EUR'];
    await server.install(readOnly: readOnly);
    final store = AccountsStore();
    addTearDown(store.dispose);
    await store.load();
    await show(tester, server, RatesScreen(store: store), readOnly: readOnly);
    server.requests.clear();
  }

  testWidgets('有帳戶用到、還沒有匯率的排在最前面', (tester) async {
    await open(tester, AccountServer());
    final words = wordsIn(tester, find.byType(RatesScreen)).join('|');
    expect(words, contains('歐元 EUR|沒有匯率|港幣 HKD|用內建的匯率|美元 USD|32|日圓 JPY|0.21'));
    expect(words, isNot(contains('TWD')));
    expect(words, contains('更新於 12/24 14:00'));
  });

  testWidgets('補上匯率；不合理的先說明', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    await press(tester, find.text('歐元 EUR'));
    await tester.enterText(find.byType(TextField), '0');
    await press(tester, find.text('存好'));
    expect(find.text('請寫大於 0 的數字，例如 31.5'), findsOneWidget);
    expect(server.writes, isEmpty);
    await tester.enterText(find.byType(TextField), '35.2');
    await press(tester, find.text('存好'));
    final sent = server.writes.single;
    expect((sent.method, sent.url.path), ('PUT', '/api/exchange-rates/EUR'));
    expect(bodyOf(sent)['rateToTwd'], 35.2);
    expect(find.text('35.2'), findsOneWidget);
    await wait(tester);
  });

  testWidgets('新增匯率：代碼要三個字母、不能重複、不用設台幣', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    await press(tester, find.text('新增匯率'));
    final code = find.byType(TextField).first;
    await tester.enterText(find.byType(TextField).last, '4.1');
    for (final (text, problem) in [
      ('HK', '請寫三個英文字母，例如 USD'),
      ('usd', '這個幣別已經有了'),
      ('TWD', '台幣固定是 1，不用設定'),
    ]) {
      await tester.enterText(code, text);
      await press(tester, find.text('存好'));
      expect(find.text(problem), findsOneWidget);
    }
    await tester.enterText(code, 'hkd');
    await press(tester, find.text('存好'));
    expect(server.writes.single.url.path, '/api/exchange-rates/HKD');
    await wait(tester);
  });

  testWidgets('刪除要確認；有帳戶在用時說明影響', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    await press(tester, find.text('美元 USD'));
    await press(tester, find.text('刪除'));
    expect(find.textContaining('改用內建的匯率換算'), findsOneWidget);
    await press(tester, find.text('取消'));
    expect(server.writes, isEmpty);
    await press(tester, find.text('美元 USD'));
    await press(tester, find.text('刪除'));
    await press(tester, find.text('刪除'));
    expect(server.writes.single.method, 'DELETE');
    expect(server.rates.containsKey('USD'), isFalse);
    await wait(tester);
  });

  testWidgets('自動更新的開關與現在更新', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    await press(tester, find.byType(Switch));
    expect(bodyOf(server.writes.single), {'autoUpdate': false});
    expect(tester.widget<ApSwitchRow>(find.byType(ApSwitchRow)).value, isFalse);
    await press(tester, find.text('現在更新'));
    expect((bodyOf(server.writes.last)['currencies'] as List).toSet(), {
      'USD',
      'JPY',
      'EUR',
      'HKD',
    });
    expect(find.text('已更新 2 筆匯率'), findsOneWidget);
    await wait(tester);
  });

  testWidgets('共享帳本不能改自動更新；檢視者什麼都不能改', (tester) async {
    final server = AccountServer()
      ..settings = {'autoUpdate': true, 'sharedLedger': true};
    await open(tester, server);
    expect(find.byType(ApSwitchRow), findsNothing);
    expect(find.text('還沒有自動更新過'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    await open(tester, AccountServer(), readOnly: true);
    expect(find.text('美元 USD'), findsOneWidget);
    for (final action in ['新增匯率', '自動更新', '現在更新']) {
      expect(find.text(action), findsNothing);
    }
    await tester.tap(find.text('美元 USD'));
    await tester.pumpAndSettle();
    expect(find.text('存好'), findsNothing);
  });

  testWidgets('讀不到時說明，再試一次就好', (tester) async {
    final server = AccountServer()
      ..override = (r) => r.url.path.startsWith('/api/exchange-rates')
          ? reply({'error': 'boom'}, 500)
          : null;
    await open(tester, server);
    await wait(tester);
    server.override = null;
    await press(tester, find.text('再試一次'));
    expect(find.text('美元 USD'), findsOneWidget);
  });

  test('匯率的寫法', () {
    expect(rateText(32), '32');
    expect(rateText(.21), '0.21');
    expect(rateText(31.500000001), '31.5');
    expect(rateText(.000038), '0.000038');
  });
}
