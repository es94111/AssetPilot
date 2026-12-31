// 第 74 次審查：新介面從頭到尾用一遍。每個測試證明一個問題，修好後應該全部通過。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'ui/tx_fixture.dart';

Future<void> _show(
  WidgetTester tester,
  TxServer server, {
  String? ledger,
}) async {
  tester.view
    ..physicalSize = const Size(400, 900)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await server.install();
  if (ledger != null) await ApiClient.instance.setActiveLedgerId(ledger);
  await tester.pumpWidget(const MaterialApp(home: TransactionsScreen()));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('新帳號的交易頁：主要按鈕是記一筆，不是「看上個月」', (tester) async {
    await _show(tester, TxServer(rows: []));
    expect(find.textContaining(trKey('uiAppTxEmpty')), findsWidgets);
    expect(
      find
              .widgetWithText(
                ButtonStyleButton,
                trKey('mobileLegacyAddTransaction'),
              )
              .evaluate()
              .isNotEmpty ||
          find.text(trKey('mobileLegacyAddTransaction')).evaluate().isNotEmpty,
      isTrue,
      reason: '空的交易頁只有「看上個月」，新的人按下去還是空的',
    );
  });

  testWidgets('只能看的人打開空的交易頁，不教他怎麼記', (tester) async {
    final server = TxServer(rows: []);
    await _show(tester, server);
    await tester.pumpWidget(const SizedBox());
    await ApiClient.instance.setActiveLedgerId('shared:1', readOnly: true);
    await tester.pumpWidget(const MaterialApp(home: TransactionsScreen()));
    await tester.pumpAndSettle();
    expect(find.text(trKey('uiHomeWelcomeViewerHint')), findsOneWidget);
    expect(find.text(trKey('uiHomeWelcomeHint')), findsNothing);
    expect(find.text(trKey('mobileLegacyAddTransaction')), findsNothing);
  });

  testWidgets('用共用帳本時，交易頁看得出現在是哪一本', (tester) async {
    final server = TxServer();
    server.override = (request) => request.url.path == '/api/ledgers'
        ? reply([
            {
              'id': 'shared:1',
              'name': '我們家',
              'isShared': true,
              'isPersonal': false,
              'role': 'editor',
              'memberCount': 2,
            },
          ])
        : null;
    await _show(tester, server, ledger: 'shared:1');
    expect(
      find.textContaining('我們家', findRichText: true),
      findsWidgets,
      reason: '只有首頁寫帳本名稱，在交易頁按＋會不知道記到哪一本',
    );
  });

  // 網頁和 App 共用同一份文字檔，同一件事卻各寫一句。
  final pairs = {
    '接下來 7 天要付的錢（首頁與固定收支）': ('uiHomeUpcomingTitle', 'uiRecurringSoon'),
    '接下來 7 天要付的錢（網頁與 App 固定收支）': ('uiRecurringSoon', 'uiAppPlanWithinWeek'),
    '找出來的固定收支': ('uiRecurringFoundTitle', 'uiAppPlanSuggested'),
    '首頁的信用卡欠款（網頁與 App）': ('uiHomeNetWorthDebt', 'uiAppHomeDebt'),
    '信用卡欠款（首頁與帳戶頁）': ('uiAppHomeDebt', 'uiAppAccDebtHint'),
  };
  for (final MapEntry(key: what, value: (web, app)) in pairs.entries) {
    test('$what 要叫同一個名字', () => expect(trKey(app), trKey(web)));
  }
}
