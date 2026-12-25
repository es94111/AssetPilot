// 只還一張卡：同幣別用轉帳，可以有小數，重送不會變成兩筆。
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/accounts/account_form.dart';
import 'package:assetpilot/screens/accounts/repay_parts.dart';
import 'package:assetpilot/screens/accounts/repay_plan.dart';
import 'package:assetpilot/screens/accounts/repay_result.dart';
import 'package:assetpilot/screens/accounts/repay_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart' show loadAppFonts;
import 'fixture.dart';

const _transfer = '/api/transactions/transfer';

List<Account> _parsed(List<Json> rows) => [
  for (final row in rows) Account.fromJson(row),
];

void main() {
  setUpAll(loadAppFonts);

  final save = find.byKey(const ValueKey('add-save'));

  Future<void> open(
    WidgetTester tester,
    AccountServer server,
    String? start,
  ) async {
    final accounts = _parsed(server.accounts);
    await show(
      tester,
      server,
      RepayScreen(
        accounts: accounts,
        start: accounts.where((a) => a.id == start).firstOrNull,
      ),
      size: const Size(420, 1100),
    );
    server.requests.clear();
  }

  Future<void> type(WidgetTester tester, String keys) async {
    for (final key in keys.split('')) {
      await tester.tap(find.text(key).last);
      await tester.pump();
    }
  }

  String amount(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const ValueKey('repay-amount'))).data!;

  String content(WidgetTester tester) =>
      wordsIn(tester, find.byType(RepayContent)).join('|');

  String payer(WidgetTester tester) =>
      wordsIn(tester, find.byKey(const ValueKey('repay-payer'))).join('|');

  group('能還哪些卡、從哪裡扣', () {
    RepayPlan plan(List<Json> rows) => RepayPlan(_parsed(rows));
    List<String> targets(RepayPlan plan) => [
      for (final target in plan.targets)
        '${target.id}:${plan.payers(target).map((a) => a.id).join(',')}',
    ];

    test('同一個帳戶扣兩張以上時能一起還；同幣別的卡也能單獨還', () {
      // 旅行卡是美元、從台幣帳戶扣，又沒有美元帳戶，只能和其他卡一起還。
      expect(targets(plan(sampleAccounts())), [
        'bank:bank:bank',
        'card:bank,cash,pay,broker',
      ]);
    });

    test('平常扣款的排第一，再來是銀行，最後是現金', () {
      final all = plan([
        account('cash', '現金', 'cash', 1),
        account('other', '別家銀行', 'bank', 1),
        account('mine', '扣款銀行', 'bank', 1),
        account('card', '卡', 'credit_card', -5, {'linkedBankId': 'mine'}),
        account('paid', '還清的卡', 'credit_card', 0, {'linkedBankId': 'mine'}),
      ]);
      expect(targets(all), ['card:mine,other,cash']);
      final [card] = all.targets;
      expect(
        [for (final a in all.payers(card)) all.method(card, a)],
        [RepayMethod.repayment, RepayMethod.transfer, RepayMethod.transfer],
      );
    });

    test('外幣卡：從同幣別扣用轉帳，從唯一的扣款帳戶扣由伺服器換算', () {
      final all = plan([
        account('twd', '台幣', 'bank', 1),
        account('usd', '美元', 'bank', 1, {'currency': 'USD'}),
        account('a', '卡', 'credit_card', -5.5, {
          'currency': 'USD',
          'linkedBankId': 'twd',
        }),
        account('b', '沒設定扣款的歐元卡', 'credit_card', -5, {'currency': 'EUR'}),
      ]);
      expect(targets(all), ['a:twd,usd', 'b:']);
      final a = all.targets.first;
      expect(
        [for (final payer in all.payers(a)) all.method(a, payer)],
        [RepayMethod.repayment, RepayMethod.transfer],
      );
    });

    test('從哪裡打開就先選哪一個', () {
      final rows = _parsed(sampleAccounts());
      final all = RepayPlan(rows);
      String? first(String? id) =>
          all.first(rows.where((a) => a.id == id).firstOrNull)?.id;
      expect(first(null), 'bank:bank');
      expect(first('bank'), 'bank:bank');
      expect(first('card'), 'card');
      expect(first('trip'), 'bank:bank');
      expect(plan([account('x', 'x', 'bank', 1)]).first(null), isNull);
    });
  });

  testWidgets('從一張卡打開只還那一張，記成轉帳', (tester) async {
    final server = AccountServer();
    await open(tester, server, 'card');
    // 每一種還法都攤開，選中的那張在下面寫欠多少。外幣卡只能一起還。
    expect(content(tester), contains('還哪一張|2 張一起還|現金回饋卡|現金回饋卡|12,450|目前欠款'));
    expect(content(tester), isNot(contains('旅行卡|US')));
    expect(find.textContaining('依欠款比例'), findsNothing);
    await type(tester, '5000');
    expect(content(tester), contains('現金回饋卡|還 5,000|7,450|還完還欠'));
    await press(tester, save);
    final body = bodyOf(server.to('POST', _transfer).single);
    expect(body.remove('clientRef'), matches(RegExp(r'^[a-f0-9]{32}$')));
    expect(body, {
      'fromId': 'bank',
      'toId': 'card',
      'amount': 5000,
      'date': '2026-12-24',
      'note': '信用卡還款',
    });
    final words = wordsIn(tester, find.byType(RepayResult)).join('|');
    expect(words, contains('現金回饋卡|還 5,000|7,450|目前欠款'));
    expect(server.byId('trip')['balance'], -86.5);
  });

  testWidgets('上一期還差的金額一按就填好', (tester) async {
    final server = AccountServer();
    server.byId('card')['lastCyclePayment'] = 5030;
    await open(tester, server, 'card');
    await press(tester, find.text('上一期還差 9,170'));
    expect(amount(tester), '9,170');
    // 上一期都繳了，就沒有這個選項。
    server.byId('card')['lastCyclePayment'] = 14200;
    await tester.pumpWidget(const SizedBox());
    await open(tester, server, 'card');
    expect(find.textContaining('上一期還差'), findsNothing);
  });

  testWidgets('同幣別的外幣卡可以還到小數', (tester) async {
    final server = AccountServer();
    server.accounts.add(
      account('usd', '美元帳戶', 'bank', 200, {'currency': 'USD'}),
    );
    await open(tester, server, 'trip');
    expect(payer(tester), startsWith('美元帳戶|從這裡扣|US\$200.00'));
    await press(tester, find.text('全部 US\$86.50'));
    expect(amount(tester), '86.5');
    expect(content(tester), contains('旅行卡|還 US\$86.50|US\$0.00|還清了'));
    expect(payer(tester), contains('US\$113.50|扣完剩'));
    await press(tester, save);
    expect(bodyOf(server.to('POST', _transfer).single)['amount'], 86.5);
    expect(server.byId('trip')['balance'], 0);
  });

  testWidgets('換一張、換帳戶：換卡片清掉金額，同幣別的帳戶留著', (tester) async {
    await open(tester, AccountServer(), 'card');
    await type(tester, '300');
    await press(tester, find.byKey(const ValueKey('repay-payer')));
    expect(find.text('餘額 3,150'), findsOneWidget);
    await press(tester, find.text('現金'));
    expect(payer(tester), startsWith('現金|從這裡扣|2,850|扣完剩'));
    expect(amount(tester), '300');
    await press(tester, find.text('2 張一起還'));
    expect(amount(tester), '0');
    expect(payer(tester), startsWith('薪轉戶'));
    expect(content(tester), contains('旅行卡'));
    expect(content(tester), contains('都從薪轉戶扣款，依欠款比例分配'));
  });

  testWidgets('轉帳沒收到回應：用同一個識別碼確認，不會變成兩筆', (tester) async {
    final server = AccountServer()..loseReply.add('POST $_transfer');
    await open(tester, server, 'card');
    await type(tester, '5000');
    await press(tester, save);
    await wait(tester);
    expect(find.textContaining('不確定有沒有記到'), findsOneWidget);
    expect(find.byType(RepayResult), findsNothing);
    server.loseReply.clear();
    await press(tester, find.byKey(const ValueKey('repay-check')));
    await wait(tester, 2);
    expect(find.byType(RepayResult), findsOneWidget);
    expect({
      for (final r in server.to('POST', _transfer)) bodyOf(r)['clientRef'],
    }, hasLength(1));
    expect(server.byId('card')['balance'], -7450);
  });

  testWidgets('伺服器說不行：改了金額要用新的識別碼', (tester) async {
    final server = AccountServer();
    await open(tester, server, 'card');
    http.Response? no(http.Request r) =>
        r.method == 'POST' ? reply({'error': '帳戶不能用'}, 400) : null;
    server.override = no;
    await type(tester, '500');
    await press(tester, save);
    expect(find.text('帳戶不能用'), findsOneWidget);
    await press(tester, save);
    await type(tester, '0');
    await press(tester, save);
    final [a, b, c] = [
      for (final r in server.to('POST', _transfer)) bodyOf(r)['clientRef'],
    ];
    expect(b, a);
    expect(c, isNot(a));
  });

  testWidgets('沒有帳戶能還外幣卡：設定扣款帳戶，存好後接著還', (tester) async {
    final server = AccountServer();
    server.byId('trip')['linkedBankId'] = null;
    await open(tester, server, 'trip');
    expect(find.text('找不到可以還這張卡的帳戶'), findsOneWidget);
    expect(find.text('換一張'), findsOneWidget);
    server.byId('card')['balance'] = 0;
    await press(tester, find.text('旅行卡'));
    expect(find.byType(AccountFormScreen), findsOneWidget);
    await press(
      tester,
      find.byWidgetPredicate((w) => w is ApSelect<String> && w.label == '扣款帳戶'),
    );
    await press(tester, find.text('薪轉戶').last);
    await press(tester, find.byKey(const ValueKey('account-save')));
    await wait(tester, 2);
    expect(payer(tester), startsWith('薪轉戶'));
    expect(content(tester), contains('旅行卡|US\$86.50|目前欠款'));
  });

  testWidgets('沒有銀行帳戶、都還清了，各自說明', (tester) async {
    await open(
      tester,
      AccountServer(
        accounts: [
          account('cash', '現金', 'cash', 100),
          account('card', '卡', 'credit_card', -100, {'currency': 'USD'}),
        ],
      ),
      null,
    );
    expect(find.textContaining('請先新增 USD 帳戶或銀行帳戶'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    await open(
      tester,
      AccountServer(
        accounts: [
          account('bank', '薪轉戶', 'bank', 100),
          account('card', '卡', 'credit_card', 0, {'linkedBankId': 'bank'}),
        ],
      ),
      'bank',
    );
    expect(find.text('目前沒有要還的卡'), findsOneWidget);
  });
}
