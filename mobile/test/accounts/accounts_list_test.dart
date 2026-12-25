// 帳戶清單：分組、每一列的內容、總資產、讀不到時的說明。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/screens/accounts/accounts_list.dart';
import 'package:assetpilot/screens/accounts/account_detail.dart';
import 'package:assetpilot/screens/accounts/account_rules.dart';
import 'package:assetpilot/screens/accounts/accounts_header.dart';
import 'package:assetpilot/screens/accounts/rates_screen.dart';
import 'package:assetpilot/screens/accounts/repay_screen.dart';
import 'package:assetpilot/screens/accounts_screen.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart' show loadAppFonts;
import 'fixture.dart';

Finder _row(String id) => find.byKey(ValueKey('account-$id'));

/// 高一點，整頁都在畫面上。
const _tall = Size(400, 2000);

void main() {
  setUpAll(loadAppFonts);

  Future<void> open(
    WidgetTester tester,
    AccountServer server, {
    bool readOnly = false,
    Size size = _tall,
  }) => show(
    tester,
    server,
    const AccountsScreen(),
    readOnly: readOnly,
    size: size,
  );

  testWidgets('依種類分組，停用的收在最後', (tester) async {
    await open(tester, AccountServer());
    final titles = ['現金與銀行', '信用卡', '證券', '已停用的信用卡'];
    final tops = [
      for (final title in titles)
        tester
            .getTopLeft(
              find
                  .descendant(
                    of: find.byType(ApCard),
                    matching: find.text(title),
                  )
                  .first,
            )
            .dy,
    ];
    expect(tops, [...tops]..sort());
    expect(find.text('其他'), findsNothing);

    expect(_row('old'), findsNothing);
    await press(tester, find.byKey(const ValueKey('accounts-disabled')));
    expect(_row('old'), findsOneWidget);
    expect(wordsIn(tester, _row('old')), ['舊卡', '沒有設定結帳日', '0', '沒有欠款']);
  });

  testWidgets('停用的卡還有欠款時，收起來也看得到共欠多少', (tester) async {
    await open(
      tester,
      AccountServer(
        accounts: [
          account('bank', '薪轉戶', 'bank', 100),
          account('old', '舊卡', 'credit_card', -2300, {'isActive': false}),
        ],
      ),
    );
    final folded = find.byKey(const ValueKey('accounts-disabled'));
    expect(wordsIn(tester, folded), ['已停用的信用卡', '1 個 · 共欠 2,300']);
    await press(tester, folded);
    expect(wordsIn(tester, _row('old')).skip(2), ['2,300', '目前欠款']);
  });

  testWidgets('總資產與三個組成和首頁的數字完全一樣', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    expect(server.netWorth['total'], 1384492);
    expect(
      wordsIn(tester, find.byType(AccountsHeader)).join(' '),
      allOf(
        contains('1,384,492'),
        contains('現金與銀行  含證券帳戶 25,000 226,710'),
        contains('投資  股票市值 1,173,000'),
        contains('負債  信用卡欠款 −15,218'),
      ),
    );
  });

  testWidgets('名稱與餘額在清單裡各只出現一次', (tester) async {
    await open(tester, AccountServer());
    for (final once in ['薪轉戶', '現金回饋卡', '186,400', '12,450']) {
      expect(find.text(once), findsOneWidget, reason: once);
    }
  });

  testWidgets('信用卡一列寫出欠多少、哪天結帳、還有幾天、這一期刷了多少', (tester) async {
    await open(tester, AccountServer());
    expect(wordsIn(tester, _row('card')), [
      '現金回饋卡',
      '1/5 結帳，還有 12 天\n這一期刷了 3,280',
      '12,450',
      '目前欠款',
    ]);
    expect(
      wordsIn(tester, _row('trip')).join('|'),
      allOf(
        contains('今天 12/24 結帳'),
        contains('US\$86.50'),
        contains('約當台幣|2,768'),
      ),
    );
    // 伺服器沒有繳款截止日，畫面不能寫。
    expect(find.textContaining('截止'), findsNothing);
    expect(find.textContaining('繳款'), findsNothing);
  });

  test('結帳日的說法：過期的範圍、沒有設定', () {
    Account card(String? end) => Account.fromJson(
      account('c', '卡', 'credit_card', 0, {'cycleEnd': end}),
    );
    final today = DateTime(2026, 12, 24);
    expect(closingText(card('2026-12-25'), today), '12/25 結帳，還有 1 天');
    expect(closingText(card('2027-01-24'), today), '1/24 結帳，還有 31 天');
    // 手上的資料是上一期的，不能寫成還有負幾天。
    expect(closingText(card('2026-12-23'), today), isNull);
    expect(closingText(card(null), today), isNull);
  });

  testWidgets('每一組寫小計：不計入的與沒有匯率的不算，多繳不抵欠款', (tester) async {
    await show(
      tester,
      AccountServer(
        accounts: [
          account('a', '薪轉戶', 'bank', 1000),
          account('b', '代管', 'bank', 500, {'excludeFromTotal': true}),
          account('c', '英鎊', 'cash', 70, {'currency': 'GBP'}),
          account('d', '日幣', 'bank', 10000, {'currency': 'JPY'}),
          account('e', '卡一', 'credit_card', -300),
          account('f', '卡二', 'credit_card', 200),
          account('g', '證券戶', 'securities', 9),
        ],
      )..missingRates = const ['GBP'],
      const AccountsScreen(),
      size: const Size(400, 1600),
    );
    final words = wordsIn(tester, find.byType(AccountsList)).join('|');
    expect(words, contains('現金與銀行|小計 3,100|'));
    expect(words, contains('信用卡|共欠 300|'));
    // 只有一個帳戶時，小計就是那一列的數字，不寫兩次。
    expect(words, contains('證券|證券戶|'));
    // 多繳的錢算在現金，寫在總資產下面。
    expect(words, contains('含證券帳戶 9、信用卡多繳 200'));
    expect(words, contains('不計入總資產：代管'));
  });

  testWidgets('多繳、沒有欠款、沒有結帳日', (tester) async {
    await open(
      tester,
      AccountServer(
        accounts: [
          account('a', '多繳卡', 'credit_card', 520, closing5),
          account('b', '新卡', 'credit_card', 0),
        ],
      ),
    );
    expect(wordsIn(tester, _row('a')).skip(2), ['520', '多繳']);
    expect(wordsIn(tester, _row('b')), ['新卡', '設定結帳日，就能看這一期刷了多少', '0', '沒有欠款']);
    expect(find.text('還款'), findsNothing);
  });

  testWidgets('缺匯率時不寫錯的約當台幣，並能去設定', (tester) async {
    final server = AccountServer(
      accounts: [
        account('eur', '歐元存款', 'bank', 800, {'currency': 'EUR'}),
      ],
    )..missingRates = ['EUR'];
    await open(tester, server);
    expect(wordsIn(tester, _row('eur')), [
      '歐元存款',
      '銀行帳戶',
      'EUR 800.00',
      '沒有匯率，沒算進去',
    ]);
    await press(tester, find.text('設定匯率'));
    expect(find.byType(RatesScreen), findsOneWidget);
  });

  testWidgets('檢視者看得到內容，沒有新增、還款與設定匯率', (tester) async {
    final server = AccountServer()..missingRates = ['JPY'];
    await open(tester, server, readOnly: true);
    expect(find.text('唯讀'), findsOneWidget);
    expect(_row('bank'), findsOneWidget);
    expect(find.byTooltip('新增帳戶'), findsNothing);
    expect(find.text('還款'), findsNothing);
    expect(find.text('設定匯率'), findsNothing);
  });

  testWidgets('沒有帳戶時引導新增；檢視者只說明', (tester) async {
    await open(tester, AccountServer(accounts: [])..stocks = 0);
    expect(find.text('先加第一個帳戶'), findsOneWidget);
    expect(find.widgetWithText(ApButton, '新增帳戶'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await open(tester, AccountServer(accounts: []), readOnly: true);
    expect(find.text('這本帳本還沒有帳戶'), findsOneWidget);
    expect(find.byType(ApButton), findsNothing);
  });

  testWidgets('隱藏金額時，句子裡的金額也藏起來', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    await setAmountsHidden(true);
    await tester.pumpAndSettle();
    final words = wordsIn(tester, find.byType(AccountsScreen)).join(' ');
    for (final amount in [
      '186,400',
      '12,450',
      '3,280',
      '10,920',
      '1,384,492',
    ]) {
      expect(words, isNot(contains(amount)));
    }
    expect(words, contains('1/5 結帳，還有 12 天'));
  });

  testWidgets('帳戶讀不到時說明原因，再試一次就好', (tester) async {
    final server = AccountServer()
      ..override = (r) =>
          r.url.path == '/api/accounts' ? reply({'error': 'boom'}, 500) : null;
    await open(tester, server);
    await wait(tester);
    expect(find.text('伺服器暫時沒有回應，你的資料都還在。'), findsOneWidget);
    server.override = null;
    await tester.tap(find.text('再試一次'));
    await wait(tester);
    expect(_row('bank'), findsOneWidget);
    expect(find.text('再試一次'), findsNothing);
  });

  testWidgets('只有總資產讀不到時，帳戶照樣顯示，也只說一次', (tester) async {
    final server = AccountServer()
      ..override = (r) =>
          r.url.path == '/api/home' ? reply({'error': 'boom'}, 500) : null;
    await open(tester, server);
    await wait(tester);
    expect(_row('bank'), findsOneWidget);
    expect(find.text('總資產暫時讀不到'), findsOneWidget);
    expect(find.text('再試一次'), findsOneWidget);
  });

  testWidgets('更新失敗時留著上次的內容並說明；連上後自己更新', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    server.down = true;
    ConnectivityService.instance.isOnline.value = false;
    await tester.drag(find.byType(ListView).first, const Offset(0, 400));
    await wait(tester, 10);
    expect(find.textContaining('沒有網路，你的資料都還在。先顯示'), findsOneWidget);
    expect(find.text('186,400'), findsOneWidget);

    server.down = false;
    server.byId('bank')['balance'] = 999;
    ConnectivityService.instance.isOnline.value = true;
    await wait(tester);
    expect(find.textContaining('沒有網路'), findsNothing);
    expect(find.text('999'), findsOneWidget);
  });

  testWidgets('比較慢的舊回應不會蓋掉新的', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    final slow = Completer<void>();
    var first = true;
    server.hold = (request) {
      if (request.url.path != '/api/accounts' || !first) return null;
      first = false;
      return slow.future;
    };
    await tester.drag(find.byType(ListView).first, const Offset(0, 400));
    await tester.pump(const Duration(seconds: 1));
    server.accounts = [account('bank', '薪轉戶', 'bank', 777)];
    ledgerChanged();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(wordsIn(tester, _row('bank')).last, '777');
    slow.complete();
    await wait(tester, 2);
    expect(wordsIn(tester, _row('bank')).last, '777');
    expect(find.text('186,400'), findsNothing);
  });

  testWidgets('過了一天，還有幾天結帳跟著變', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    LedgerClock.overrideUtcNow = () => DateTime.utc(2026, 12, 24, 16, 1);
    LedgerClock.tick();
    await tester.pumpAndSettle();
    expect(wordsIn(tester, _row('card'))[1], startsWith('1/5 結帳，還有 11 天'));
  });

  testWidgets('換帳本時不會留著上一本的帳戶', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    server.accounts = [account('other', '別本帳的現金', 'cash', 5)];
    await ApiClient.instance.setActiveLedgerId('shared:2', readOnly: true);
    ledgerChanged();
    await wait(tester, 2);
    expect(find.text('薪轉戶'), findsNothing);
    expect(find.text('別本帳的現金'), findsOneWidget);
  });

  testWidgets('手機點一列打開整頁，平板在右邊', (tester) async {
    await open(tester, AccountServer(), size: const Size(400, 850));
    await press(tester, _row('bank'));
    expect(find.byType(AccountDetailView), findsOneWidget);
    expect(_row('bank'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    await open(tester, AccountServer(), size: const Size(1100, 800));
    expect(find.text('選一個帳戶，這裡會顯示明細'), findsOneWidget);
    await press(tester, _row('bank'));
    expect(find.byType(AccountDetailView), findsOneWidget);
    expect(_row('bank'), findsOneWidget);
    await tester.tap(find.byTooltip('關閉'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountDetailView), findsNothing);
  });

  testWidgets('從信用卡這一組直接記錄還款', (tester) async {
    await open(tester, AccountServer());
    await press(tester, find.text('還款'));
    expect(find.byType(RepayScreen), findsOneWidget);
  });
}
