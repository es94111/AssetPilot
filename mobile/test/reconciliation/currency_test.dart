// 補記的幣別與取整數：外幣不能當成台幣，記成多少要照實說。規則和網頁的
// tests/lib/reconcileStatement.test.ts 用同一組數字。
import 'dart:convert';

import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/reconciliation/gap.dart';
import 'package:assetpilot/screens/reconciliation/limits.dart';
import 'package:assetpilot/screens/reconciliation/result_screen.dart';
import 'package:assetpilot/screens/reconciliation/statement_money.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../settings/steps.dart' hide Json, reply;
import 'fixture.dart';

const _create = 'POST /api/transactions';

void main() {
  group('規則', () {
    DiffItem item(String id, num bank, {bool income = false}) => DiffItem(
      id: id,
      kind: DiffKind.statementOnly,
      date: '2026-12-10',
      income: income,
      statementAmount: bank,
    );

    test('補記取整數以後，差的那幾角仍然算在差額裡；外幣不和台幣相減', () {
      final items = [item('a', 100.5), item('b', 100.5, income: true)];
      final marks = {'a': DiffMark.added, 'b': DiffMark.added};
      num gap(Map<String, Booked> booked) =>
          summarize(items, marks, booked).gap;
      expect(gap({'a': (currency: 'TWD', amount: 101)}), -.5);
      expect(gap({'b': (currency: 'TWD', amount: 101)}), .5);
      expect(gap({'a': (currency: 'USD', amount: 100.5)}), 0);
      expect(gap({}), 0);
    });

    test('台幣帳會記成多少，和伺服器的取整數相同', () {
      expect([100.5, 100.49, 100.495, .5, .49, 35].map(wholeTwd), [
        101,
        100,
        101,
        1,
        0,
        35,
      ]);
      expect([100.5, 1280, .07].map(exactMoney), ['100.50', '1,280', '0.07']);
    });

    test('寫了外幣就照寫的，寫台幣還要看帳戶，分不出來就請人選', () {
      final accounts = [
        Account.fromJson({'id': 'bank', 'currency': 'TWD'}),
        Account.fromJson({'id': 'usd', 'currency': 'USD'}),
      ];
      String of(String code, String id, [List<Account>? list]) =>
          statementCurrency(code, id, list ?? accounts);
      expect(of('USD', 'usd'), 'USD');
      expect(of('usd ', 'bank'), 'USD');
      expect(of('TWD', 'bank'), 'TWD');
      expect(of('', 'bank'), 'TWD');
      expect(of('TWD', 'usd'), '');
      expect(of('TWD', 'gone'), '');
      expect(of(r'NT$', 'bank'), '');
      expect(of('TWD', ''), '');
      expect(of('TWD', '', accounts.sublist(0, 1)), 'TWD');
      expect(statementCurrency('TWD', 'bank', null), '');
    });

    test('送出去有多大、OFX 有幾筆', () {
      expect(bodySize({'a': '中"'}), 13);
      expect(megabytes(maxRequestBytes), '10');
      expect(megabytes(maxRequestBytes + 1), '10.1');
      const row = '<STMTTRN><DTPOSTED>20261201<TRNAMT>-5<FITID>1';
      expect(
        countOfx('<OFX>$row$row</STMTTRN><stmttrn><DTPOSTED>壞的<TRNAMT>5'),
        2,
      );
    });
  });

  late ReconcileServer server;
  // 沒收到回應的紀錄在關掉 App 以前都留著，每個測試用不同的差異。
  var round = 5000;
  setUp(() {
    server = ReconcileServer()..start();
    round += 10;
  });

  List<Json> added() => [
    for (final tx in server.transactions)
      if ('${tx['id']}'.startsWith('n')) tx,
  ];

  List<Json> sent() => [
    for (final request in server.to('/api/transactions', 'POST'))
      jsonDecode(request.body) as Json,
  ];

  Future<void> open(
    WidgetTester tester,
    num bank, {
    String account = 'bank',
    String currency = 'TWD',
    bool income = false,
    List<num> more = const [],
  }) async {
    final id = server.addSession(
      accountId: account,
      currency: currency,
      diffs: [
        for (final (index, amount) in [bank, ...more].indexed)
          diff(
            round + index,
            'statement_only',
            '2026-12-${20 - index}',
            bank: amount,
            income: income,
            bankText: '第 ${index + 1} 筆',
          ),
      ],
    );
    await openPage(tester, ReconcileResultScreen(id: id));
    await press(tester, find.text('補記這一筆').first);
    await settle(tester);
  }

  Future<void> save(WidgetTester tester) async {
    await press(tester, '存好');
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
  }

  Future<void> calm(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 12));
    await settle(tester);
  }

  group('台幣只記整數', () {
    testWidgets('先說會記成多少，記好後差的那一點還在差額裡', (tester) async {
      await open(tester, 100.5);
      expect(find.text('帳上比銀行多 100.50 元'), findsOneWidget);
      expect(find.text('−100.50'), findsNWidgets(2));
      expect(has('會記成 101，和銀行差 0.50'), findsOneWidget);
      await save(tester);
      expect(added().single['amount'], 101);
      expect(find.text('帳上比銀行少 0.50 元'), findsOneWidget);
      expect(has('帳上記的是 101，和銀行差 0.50'), findsOneWidget);
      expect(has('補記「第 1 筆」101'), findsOneWidget);
      await press(tester, '復原');
      expect(find.text('帳上比銀行多 100.50 元'), findsOneWidget);
      expect(has('帳上記的是'), findsNothing);
      await calm(tester);
    });

    testWidgets('整數的照舊，不多說', (tester) async {
      await open(tester, 35, income: true);
      expect(has('會記成'), findsNothing);
      await save(tester);
      expect(has('重新匯入時還是會列出來'), findsNothing);
      expect(added().single['amount'], 35);
      await calm(tester);
    });

    testWidgets('不到 0.5 元記不進去，說明原因，不送出', (tester) async {
      await open(tester, .3);
      expect(has('不到 0.5 元，記不進去'), findsOneWidget);
      expect(enabled(tester, '存好'), isFalse);
      expect(server.to('/api/transactions', 'POST'), isEmpty);
    });

    testWidgets('以前補記過、後來改了金額：照帳上現在的算', (tester) async {
      await open(tester, 100);
      await save(tester);
      await calm(tester);
      added().single['amount'] = 90;
      await press(tester, '取消標示');
      await press(tester, '補記這一筆');
      await save(tester);
      expect(added().single['amount'], 90);
      expect(find.text('帳上比銀行多 10 元'), findsOneWidget);
      expect(has('帳上記的是 90，和銀行差 10'), findsOneWidget);
      await calm(tester);
    });

    testWidgets('隱藏金額時，這些說明也沒有數字', (tester) async {
      await tester.runAsync(() => setAmountsHidden(true));
      await open(tester, 100.5);
      expect(has('100.50'), findsNothing);
      expect(has('101'), findsNothing);
      await save(tester);
      expect(has('101'), findsNothing);
      await calm(tester);
    });
  });

  group('外幣', () {
    testWidgets('明細寫了美元：用美元和帳本的匯率記，帳戶只列美元的', (tester) async {
      await open(tester, 12.5, account: 'usd', currency: 'USD');
      expect(has('外幣帳戶會用換算後的台幣金額比對'), findsOneWidget);
      expect(find.text(r'−US$12.50'), findsOneWidget);
      expect(has('約 NT\$394'), findsOneWidget);
      expect(find.text('美元帳戶'), findsWidgets);
      await save(tester);
      final body = sent().single;
      expect(
        [
          for (final key in ['amount', 'currency', 'fxRate', 'fxFee'])
            body[key],
        ],
        [12.5, 'USD', 31.5, 0],
      );
      expect(body['accountId'], 'usd');
      expect(has(r'帳上記的是 US$12.50。對帳用換算後的台幣比'), findsOneWidget);
      await calm(tester);
    });

    testWidgets('CSV 沒寫幣別、帳戶是外幣：一定要自己選，下一筆沿用', (tester) async {
      await open(tester, 12.5, account: 'usd', more: [8]);
      expect(has('看不出是哪一種錢'), findsOneWidget);
      await save(tester);
      expect(has('先選這筆錢的幣別'), findsOneWidget);
      expect(server.to('/api/transactions', 'POST'), isEmpty);
      await press(tester, '請選擇');
      await press(tester, find.textContaining('USD').last);
      await save(tester);
      expect(sent().single['currency'], 'USD');
      await calm(tester);
      await press(tester, '補記這一筆');
      expect(find.text(r'−US$8.00'), findsOneWidget);
    });

    testWidgets('沒有匯率時不猜，自己填了才記', (tester) async {
      server.rates = {};
      await open(tester, 12.5, account: 'usd', currency: 'USD');
      await save(tester);
      expect(has('填匯率，要大於 0'), findsOneWidget);
      expect(server.to('/api/transactions', 'POST'), isEmpty);
      await type(tester, '匯率（1 USD = ? TWD）', '32');
      await save(tester);
      expect(added().single['amount'], 400);
      await calm(tester);
    });

    testWidgets('沒收到回應後再按一次：同一筆外幣，不重複也不改成台幣', (tester) async {
      server.lost.add(_create);
      await open(tester, 12.5, account: 'usd', currency: 'USD');
      await save(tester);
      expect(has('不確定有沒有存好'), findsOneWidget);
      await save(tester);
      expect(added(), hasLength(1));
      expect(added().single['currency'], 'USD');
      expect(server.requests.where((r) => r.method == 'PUT'), isEmpty);
      await calm(tester);
    });

    testWidgets('全部帳戶一起比、又有外幣帳戶：也要自己選', (tester) async {
      await open(tester, 12.5, account: '');
      expect(has('看不出是哪一種錢'), findsOneWidget);
      await press(tester, '請選擇');
      await press(tester, find.textContaining('TWD').last);
      expect(has('會記成 13，和銀行差 0.50'), findsOneWidget);
    });
  });
}
