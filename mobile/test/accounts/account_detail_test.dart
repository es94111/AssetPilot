// 帳戶明細：走勢、每期帳單、最近交易、停用、刪除。
import 'package:assetpilot/screens/accounts/account_cycles.dart';
import 'package:assetpilot/screens/accounts/account_detail.dart';
import 'package:assetpilot/screens/accounts/account_form.dart';
import 'package:assetpilot/screens/accounts/repay_screen.dart';
import 'package:assetpilot/screens/accounts_screen.dart';
import 'package:assetpilot/screens/transaction_detail_screen.dart';
import 'package:assetpilot/screens/transactions/tx_row.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:assetpilot/ui/charts/charts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart' show loadAppFonts;
import 'fixture.dart';

void main() {
  setUpAll(loadAppFonts);

  /// 從清單打開一個帳戶。畫面很高，整頁的內容都在。
  Future<void> open(
    WidgetTester tester,
    AccountServer server,
    String id, {
    bool readOnly = false,
  }) async {
    await show(
      tester,
      server,
      const AccountsScreen(),
      readOnly: readOnly,
      size: const Size(400, 2400),
    );
    await press(tester, find.byKey(ValueKey('account-$id')));
  }

  testWidgets('信用卡：欠款、結帳日、走勢、帳單、最近交易、設定', (tester) async {
    await open(tester, AccountServer(), 'card');
    final words = wordsIn(tester, find.byType(AccountDetailView)).join('|');
    // 內容與順序和網頁相同。
    var at = -1;
    for (final part in [
      '信用卡|目前欠款|NT\$ 12,450',
      '1/5|結帳日，還有 12 天|這一期刷了|3,280|上一期帳單|11/6–12/5|14,200|已還 14,200',
      '依你的記帳計算。繳款截止日和最低應繳請看銀行帳單。',
      '記錄還款',
      '近一年欠款',
      '最近交易',
      '看全部',
      '每期帳單|12/6–1/5|這一期|3,280|還沒結帳|11/6–12/5|13,470|已還 5,030',
      '結帳後下一期內還的錢，算回那一期帳單。',
      '帳戶資料|幣別|台幣 TWD|扣款帳戶|薪轉戶|結帳日|每月 5 號|海外手續費|1.5%|期初欠款|0',
      '總資產|計入總資產|對帳|用銀行明細核對，找出漏記的',
    ]) {
      final next = words.indexOf(part);
      expect(next, greaterThan(at), reason: '$part\n$words');
      at = next;
    }
  });

  testWidgets('走勢寫出和上個月底比，信用卡用多欠、少欠', (tester) async {
    final server = AccountServer();
    late List<num> values;
    server.override = (r) => r.url.path.endsWith('/history')
        ? reply({
            'currency': 'TWD',
            'points': [
              for (final (at, value) in values.indexed)
                {
                  'date': ['2026-10-31', '2026-11-30', '2026-12-24'][at],
                  'balance': value,
                },
            ],
          })
        : null;
    for (final (id, points, said) in [
      ('bank', [0, 48000, 50000], '比上個月底多 2,000'),
      ('bank', [0, 50000, 48000], '比上個月底少 2,000'),
      ('card', [-300, -1200, -900], '比上個月底少欠 300'),
      ('card', [-300, -900, -1200], '比上個月底多欠 300'),
      ('card', [-300, -900, -900], '和上個月底一樣'),
      ('bank', [0, 0, 5], '下個月就能看到走勢'),
      ('bank', [0, 0, 0], '這一年都是 0，還沒有走勢'),
    ]) {
      values = points;
      await open(tester, server, id);
      expect(find.text(said), findsOneWidget, reason: said);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('銀行帳戶列出從這裡扣款的卡，按了打開那一張', (tester) async {
    await open(tester, AccountServer(), 'bank');
    final words = wordsIn(tester, find.byType(AccountDetailView)).join('|');
    expect(words, contains('從這裡扣款的信用卡|現金回饋卡|12,450|目前欠款|旅行卡|US\$86.50'));
    expect(find.text('記錄還款'), findsNothing);
    await press(tester, find.text('旅行卡'));
    expect(find.text('記錄還款'), findsOneWidget);
    expect(find.text('（1 USD = 32）'), findsOneWidget);
  });

  testWidgets('欠款的走勢畫成正數，最後一點就是目前欠款', (tester) async {
    await open(tester, AccountServer(), 'card');
    final chart = tester.widget<ApLine>(find.byType(ApLine));
    expect(chart.series.single.values.last, 12450);
    expect(chart.series.single.values, everyElement(greaterThan(0)));
    expect(chart.dates.last, DateTime(2026, 12, 24));
  });

  testWidgets('舊的伺服器沒有走勢時整塊不出現，也不說出錯', (tester) async {
    await open(tester, AccountServer()..hasHistory = false, 'bank');
    await wait(tester);
    expect(find.byType(ApLine), findsNothing);
    expect(find.textContaining('近一年'), findsNothing);
    expect(find.textContaining('讀不到'), findsNothing);
    expect(find.text('最近交易'), findsOneWidget);
  });

  for (final (name, answer) in [
    ('不是預期的格式', () => reply({'points': '壞掉'})),
    ('網頁', () => http.Response('<html></html>', 200)),
  ]) {
    testWidgets('走勢的回應是$name時不顯示這一塊', (tester) async {
      final server = AccountServer()
        ..override = (r) => r.url.path.endsWith('/history') ? answer() : null;
      await open(tester, server, 'bank');
      await wait(tester);
      expect(find.byType(ApLine), findsNothing);
      expect(find.textContaining('讀不到'), findsNothing);
      expect(find.text('最近交易'), findsOneWidget);
    });
  }

  testWidgets('每期帳單先列四期，可以打開全部十二期', (tester) async {
    await open(tester, AccountServer(), 'card');
    Finder ranges() => find.descendant(
      of: find.byType(AccountCycles),
      matching: find.textContaining('–'),
    );
    expect(ranges(), findsNWidgets(4));
    expect(find.text('還沒結帳'), findsOneWidget);
    await press(tester, find.text('看全部 12 期'));
    expect(ranges(), findsNWidgets(12));
    await press(tester, find.text('只看最近幾期'));
    expect(ranges(), findsNWidgets(4));
  });

  testWidgets('一塊讀不到時只有那一塊說明，再試一次就好', (tester) async {
    final server = AccountServer()
      ..override = (r) =>
          r.url.path.endsWith('/cycles') ? reply({'error': 'boom'}, 500) : null;
    await open(tester, server, 'card');
    await wait(tester);
    expect(find.text('這一塊暫時讀不到'), findsOneWidget);
    expect(find.byType(TxRow), findsWidgets);
    server.override = null;
    await press(tester, find.text('再試一次'));
    await wait(tester, 2);
    expect(find.text('這一塊暫時讀不到'), findsNothing);
    expect(find.text('12/6–1/5'), findsOneWidget);
  });

  testWidgets('最近交易只列這個帳戶的五筆，不重複寫帳戶名稱', (tester) async {
    final server = AccountServer();
    await open(tester, server, 'card');
    final rows = tester.widgetList<TxRow>(find.byType(TxRow)).toList();
    expect(rows, hasLength(5));
    expect(rows.map((row) => row.tx.accountId).toSet(), {'card'});
    for (final row in rows.where((row) => !row.tx.isTransfer)) {
      expect(row.refs.subtitle(row.tx), isNot(contains('現金回饋卡')));
    }
    await press(tester, find.byType(TxRow).first);
    expect(find.byType(TransactionDetailScreen), findsOneWidget);
  });

  testWidgets('「看全部」打開這個帳戶、所有日期的交易清單', (tester) async {
    final server = AccountServer();
    await open(tester, server, 'bank');
    server.requests.clear();
    await press(tester, find.text('看全部'));
    expect(find.byType(TransactionsScreen), findsOneWidget);
    final query = server.to('GET', '/api/transactions').last.url;
    expect(query.queryParameters['accountId'], 'bank');
    expect(query.queryParameters['dateFrom'] ?? '', '');
    expect(query.queryParameters['type'] ?? '', '');
    // 十一月的薪水不在這個月，也要看得到。
    expect(find.text('十一月薪水'), findsOneWidget);
  });

  testWidgets('停用卡片送出版本，欠款還在、一樣可以還；隨時能再啟用', (tester) async {
    final server = AccountServer();
    await open(tester, server, 'card');
    await press(tester, find.text('停用卡片'));
    expect(find.text('已停用「現金回饋卡」，記帳時不會再出現'), findsOneWidget);
    await wait(tester, 2);
    final sent = server.writes.single;
    expect((sent.method, sent.url.path), ('PUT', '/api/accounts/card'));
    expect(bodyOf(sent), {'isActive': false, 'expectedUpdatedAt': 1000});
    expect(find.text('信用卡 · 信用卡已停用'), findsOneWidget);
    expect(find.text('記錄還款'), findsOneWidget);

    await press(tester, find.text('啟用卡片'));
    await wait(tester, 2);
    expect(bodyOf(server.writes.last), {
      'isActive': true,
      'expectedUpdatedAt': 1001,
    });
  });

  testWidgets('剛在別的地方改過時不蓋掉，先換成現在的內容', (tester) async {
    final server = AccountServer();
    await open(tester, server, 'card');
    server.byId('card')
      ..['name'] = '改過的卡'
      ..['updatedAt'] = 2000;
    await press(tester, find.text('停用卡片'));
    await wait(tester, 2);
    expect(find.textContaining('剛才在別的地方改過'), findsOneWidget);
    expect(server.byId('card')['isActive'], true);
    expect(find.text('改過的卡'), findsWidgets);
  });

  testWidgets('有交易的帳戶不能刪，說明原因並能去看交易', (tester) async {
    final server = AccountServer();
    await open(tester, server, 'bank');
    await press(tester, find.byTooltip('刪除帳戶'));
    expect(find.text('「薪轉戶」不能刪除'), findsOneWidget);
    expect(find.textContaining('還有 3 筆交易用到'), findsOneWidget);
    await press(tester, find.text('看交易'));
    expect(find.byType(TransactionsScreen), findsOneWidget);
    expect(server.writes, isEmpty);
  });

  testWidgets('刪除寫出名稱、餘額、會影響的卡，並送出版本', (tester) async {
    final server = AccountServer(
      accounts: [
        account('empty', '備用戶頭', 'bank', 1200),
        account('card', '副卡', 'credit_card', 0, {'linkedBankId': 'empty'}),
      ],
    );
    await open(tester, server, 'empty');
    await press(tester, find.byTooltip('刪除帳戶'));
    expect(find.text('刪除「備用戶頭」？'), findsOneWidget);
    expect(find.textContaining('餘額 1,200'), findsOneWidget);
    expect(find.textContaining('副卡 會變成沒有設定扣款帳戶'), findsOneWidget);
    await press(tester, find.widgetWithText(TextButton, '取消'));
    expect(server.writes, isEmpty);

    await press(tester, find.byTooltip('刪除帳戶'));
    await press(tester, find.text('刪除'));
    expect(find.text('已刪除「備用戶頭」'), findsOneWidget);
    await wait(tester, 2);
    expect(bodyOf(server.writes.single), {'expectedUpdatedAt': 1000});
    expect(find.byType(AccountDetailView), findsNothing);
    expect(find.byKey(const ValueKey('account-empty')), findsNothing);
  });

  testWidgets('刪除沒有收到回應：確認已經刪掉才說刪除', (tester) async {
    final server = AccountServer()..loseReply.add('DELETE /api/accounts/yen');
    await open(tester, server, 'yen');
    await press(tester, find.byTooltip('刪除帳戶'));
    await press(tester, find.text('刪除'));
    expect(find.text('已刪除「日幣帳戶」'), findsOneWidget);
    await wait(tester);
    expect(server.writes, hasLength(1));
  });

  testWidgets('刪除時別人剛改過：不刪，換成現在的內容', (tester) async {
    final server = AccountServer();
    await open(tester, server, 'yen');
    await press(tester, find.byTooltip('刪除帳戶'));
    server.byId('yen')
      ..['balance'] = 1
      ..['updatedAt'] = 2000;
    await press(tester, find.text('刪除'));
    await wait(tester, 2);
    expect(find.byType(AccountDetailView), findsOneWidget);
    expect(find.textContaining('剛才在別的地方改過'), findsOneWidget);
    expect(server.accounts.any((a) => a['id'] == 'yen'), isTrue);
  });

  testWidgets('看到一半帳戶被別人刪掉', (tester) async {
    final server = AccountServer();
    await open(tester, server, 'yen');
    server.accounts = [...server.accounts]
      ..removeWhere((a) => a['id'] == 'yen');
    ledgerChanged();
    await wait(tester, 2);
    expect(find.text('這個帳戶已經不在這本帳裡了'), findsOneWidget);
    expect(find.text('編輯帳戶'), findsNothing);
    expect(find.byTooltip('刪除帳戶'), findsNothing);
  });

  testWidgets('檢視者只能看：沒有還款、編輯、停用、刪除', (tester) async {
    final server = AccountServer();
    await open(tester, server, 'card', readOnly: true);
    for (final action in ['記錄還款', '編輯帳戶', '停用卡片']) {
      expect(find.text(action), findsNothing);
    }
    expect(find.byTooltip('刪除帳戶'), findsNothing);
    expect(find.text('看這個帳戶的對帳結果'), findsOneWidget);
    expect(find.text('看全部'), findsOneWidget);
  });

  testWidgets('還款與編輯從明細打開，沒有欠款就沒有還款', (tester) async {
    await open(tester, AccountServer(), 'card');
    await press(tester, find.text('編輯帳戶'));
    expect(find.byType(AccountFormScreen), findsOneWidget);
    Navigator.of(tester.element(find.byType(AccountFormScreen))).pop();
    await tester.pumpAndSettle();
    await press(tester, find.text('記錄還款'));
    expect(find.byType(RepayScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    await open(tester, AccountServer(), 'yen');
    expect(find.text('記錄還款'), findsNothing);
  });

  testWidgets('還沒設定結帳日的卡可以直接去設定', (tester) async {
    final server = AccountServer(
      accounts: [account('new', '新辦的卡', 'credit_card', 0)],
    );
    await open(tester, server, 'new');
    expect(find.text('每期帳單'), findsNothing);
    expect(
      server.requests.where((r) => r.url.path.endsWith('/cycles')),
      isEmpty,
    );
    await press(tester, find.text('設定結帳日'));
    expect(find.byType(AccountFormScreen), findsOneWidget);
  });
}
