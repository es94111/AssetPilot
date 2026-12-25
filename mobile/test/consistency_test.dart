// 第五輪：App 和網頁說同一件事。帳本名稱、新帳號、交易頁、帳戶順序、還款入口。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/accounts/repay_screen.dart';
import 'package:assetpilot/screens/accounts_screen.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/home/home_body.dart' show homeTime;
import 'package:assetpilot/screens/home/home_data.dart';
import 'package:assetpilot/screens/ledger_title.dart';
import 'package:assetpilot/screens/transactions/tx_filter.dart';
import 'package:assetpilot/screens/transactions/tx_row.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'accounts/fixture.dart' as acc;
import 'add/add_harness.dart' as add;
import 'entry/more_fixture.dart' show catchLinks;
import 'home/fixture.dart' as home;
import 'ui/tx_fixture.dart';

const _mine = {
  'id': 'personal:me',
  'name': 'Personal',
  'isShared': false,
  'isPersonal': true,
  'role': 'owner',
  'memberCount': 1,
};
Json _family([String role = 'editor']) => {
  'id': 'shared:1',
  'name': '我們家',
  'isShared': true,
  'isPersonal': false,
  'role': role,
  'memberCount': 2,
};

void main() {
  // 帳本清單記在 ApiClient 裡，每個測試重新開始。
  tearDown(() => ApiClient.instance.clearActiveLedger());

  void tall(WidgetTester tester, [double height = 2600]) {
    tester.view
      ..physicalSize = Size(400, height)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> open(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(theme: buildAssetPilotTheme(Brightness.light), home: page),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Finder words(String text) => find.textContaining(text, findRichText: true);
  final addButton = find.widgetWithText(
    ApButton,
    trKey('mobileLegacyAddTransaction'),
  );
  final importButton = find.widgetWithText(ApButton, '匯入以前的紀錄');

  group('首頁', () {
    late home.FakeHomeServer server;
    setUp(() async {
      server = home.FakeHomeServer()..install();
      await ApiClient.instance.setActiveLedgerId('personal:me');
    });

    Future<void> show(WidgetTester tester) =>
        open(tester, DashboardScreen(onLedgerChanged: () {}));

    home.Json blank() => server.home
      ..addAll({
        'income': 0,
        'expense': 0,
        'net': 0,
        'budget': null,
        'previous': {'through': '2026-11-24', 'income': 0, 'expense': 0},
        'daily': List.filled(24, 0),
        'previousDaily': List.filled(30, 0),
        'categories': <Object>[],
        'incomeCategories': <Object>[],
        'recent': <Object>[],
        'upcoming': {'days': 7, 'expense': 0, 'income': 0, 'items': <Object>[]},
        'netWorth': {
          'total': 0,
          'cash': 0,
          'stocks': 0,
          'debt': 0,
          'unpricedStocks': 0,
          'missingRates': <Object>[],
        },
        'todo': {
          'invoices': 0,
          'uncategorized': 0,
          'recurring': 0,
          'shortfall': null,
        },
      });

    testWidgets('只有一本帳不寫名稱；有第二本就寫，按一下可以換', (tester) async {
      tall(tester);
      server.others['/api/ledgers'] = (_) => [_mine];
      await tester.runAsync(ApiClient.instance.ledgers);
      await show(tester);
      expect(find.text('個人帳本'), findsNothing);

      server.others['/api/ledgers'] = (_) => [_mine, _family()];
      await tester.runAsync(ApiClient.instance.ledgers);
      await tester.pumpAndSettle();
      await tap(tester, find.text('個人帳本'));
      await tap(tester, find.text('我們家'));
      expect(ApiClient.instance.activeLedgerId, 'shared:1');
      expect(find.text('我們家'), findsOneWidget);
    });

    testWidgets('新帳號只有一張大卡，匯入會打開網頁版', (tester) async {
      tall(tester);
      blank();
      final opened = catchLinks(tester);
      await show(tester);
      expect(find.byType(ApCard), findsOneWidget);
      expect(find.text('先記一筆今天花的錢'), findsOneWidget);
      expect(addButton, findsOneWidget);
      // 結餘已經是最大的數字，旁邊寫收入。
      expect(words('本月結餘'), findsOneWidget);
      expect(words('收入'), findsWidgets);
      await tap(tester, importButton);
      expect(opened.last, '${ApiClient.instance.baseUrl}/settings/export');
    });

    testWidgets('檢視者看新的帳本：只說還沒有，不叫他記帳', (tester) async {
      tall(tester);
      blank();
      await ApiClient.instance.setActiveLedgerId('shared:1', readOnly: true);
      server.others['/api/ledgers'] = (_) => [_mine, _family('viewer')];
      await show(tester);
      expect(find.text('這本帳還沒有紀錄'), findsOneWidget);
      expect(addButton, findsNothing);
      expect(importButton, findsNothing);
    });

    testWidgets('有餘額或上個月有紀錄，就不是新帳號', (tester) async {
      tall(tester);
      blank()['netWorth'] = {'total': 100, 'cash': 100, 'stocks': 0, 'debt': 0};
      await show(tester);
      expect(find.text('先記一筆今天花的錢'), findsNothing);
      expect(find.text(trKey('uiAppHomeRecent')), findsOneWidget);
    });

    testWidgets('花在哪裡：先說比上月同期多花多少，再寫合計；其他可以展開', (tester) async {
      tall(tester);
      await show(tester);
      expect(find.text('比上月同期多花 3,590'), findsOneWidget);
      expect(find.text('合計 35,237'), findsOneWidget);
      expect(find.text('醫療'), findsNothing);
      await tap(tester, find.textContaining(RegExp(r'^其他 \d 類$')));
      expect(find.text('醫療'), findsOneWidget);
    });

    testWidgets('日期在今天以後的支出，不算進和上月同期的比較', (tester) async {
      tall(tester);
      server.home['expenseAfterToday'] = 590;
      await show(tester);
      expect(find.text('比上月同期多花 3,000'), findsOneWidget);
    });

    testWidgets('接下來 7 天寫要付、會收到多少，有固定收支的連結', (tester) async {
      tall(tester);
      server.home['upcoming'] = {
        'days': 7,
        'expense': 1200,
        'income': 68500,
        'items': [
          for (final (id, type, amount) in [
            ('gym', 'expense', 1200),
            ('pay', 'income', 68500),
          ])
            {
              'id': id,
              'kind': 'recurring',
              'date': '2026-12-28',
              'daysAway': 4,
              'title': id,
              'type': type,
              'amount': amount,
              'accountName': '',
            },
        ],
      };
      await show(tester);
      expect(find.text('2 筆，要付 1,200，會收到 68,500'), findsOneWidget);
      expect(find.text('固定收支'), findsOneWidget);
      // 同一天收入在前。
      expect(
        tester.getTopLeft(find.text('pay')).dy,
        lessThan(tester.getTopLeft(find.text('gym')).dy),
      );
    });

    testWidgets('信用卡欠款那一列按進去就是還款，檢視者沒有', (tester) async {
      tall(tester);
      (server.home['netWorth'] as Map)['debt'] = -12450;
      server.others['/api/accounts'] = (_) => acc.sampleAccounts();
      await show(tester);
      await tap(tester, find.text('信用卡欠款'));
      expect(find.byType(RepayScreen), findsOneWidget);
    });

    testWidgets('鈴鐺寫數字', (tester) async {
      await show(tester);
      final bell = tester.widget<ApIconButton>(
        find.byWidgetPredicate(
          (w) => w is ApIconButton && w.icon == ApIcons.bell,
        ),
      );
      expect(bell.badge, 6);
      expect(bell.label, '待處理，6 件');
    });

    test('更新時間補 0', () {
      final now = DateTime.now();
      expect(homeTime(DateTime(now.year, now.month, now.day, 1, 7)), '01:07');
    });

    test('同一天：收入在前，同類照金額大到小', () {
      final data = HomeUpcoming.fromJson({
        'items': [
          for (final (title, type, amount, date) in [
            ('房租', 'expense', 18000, '2027-01-05'),
            ('電費', 'expense', 900, '2027-01-04'),
            ('健身房', 'expense', 1200, '2027-01-05'),
            ('薪水', 'income', 68500, '2027-01-05'),
          ])
            {'title': title, 'type': type, 'amount': amount, 'date': date},
        ],
      });
      expect(
        [for (final item in data.items) item.title],
        ['電費', '薪水', '房租', '健身房'],
      );
    });
  });

  group('交易', () {
    Future<TxServer> show(
      WidgetTester tester, {
      List<Json>? rows,
      bool readOnly = false,
      double height = 1400,
    }) async {
      tall(tester, height);
      final server = TxServer(rows: rows);
      await server.install();
      if (readOnly) {
        await ApiClient.instance.setActiveLedgerId('shared:1', readOnly: true);
        server.override = (r) =>
            r.url.path == '/api/ledgers' ? reply([_family('viewer')]) : null;
      }
      await open(tester, const TransactionsScreen());
      return server;
    }

    testWidgets('新帳號只有一張大卡，沒有篩選和空的區塊', (tester) async {
      await show(tester, rows: []);
      expect(addButton, findsOneWidget);
      expect(importButton, findsOneWidget);
      expect(find.byType(ApChip), findsNothing);
      expect(find.text(trKey('featuresCalendarTitle')), findsNothing);
    });

    testWidgets('檢視者看到空的帳本，沒有按鈕', (tester) async {
      await show(tester, rows: [], readOnly: true);
      expect(find.text('還沒有交易'), findsOneWidget);
      expect(find.byType(ApButton), findsNothing);
    });

    testWidgets('這個月是空的：主要按鈕是記一筆，旁邊是看 11 月', (tester) async {
      await show(
        tester,
        rows: [tx('old', '2026-11-03', 90, 'lunch', 'cash', '便當')],
      );
      expect(find.text('12 月還沒有交易'), findsOneWidget);
      expect(addButton, findsOneWidget);
      await tap(tester, find.text('看 11 月'));
      expect(find.text('便當'), findsOneWidget);
    });

    testWidgets('寫出期間與總筆數，行事曆有文字', (tester) async {
      final server = await show(tester);
      expect(find.text('本月 12/1–12/31'), findsOneWidget);
      final december = server.rows.where(
        (r) => '${r['date']}'.startsWith('2026-12'),
      );
      expect(december, isNotEmpty);
      expect(find.textContaining(RegExp(r'^共 \d+ 筆$')), findsOneWidget);
      expect(find.text('行事曆'), findsOneWidget);
    });

    testWidgets('店名旁邊看得到標籤，多的寫 +1', (tester) async {
      await show(
        tester,
        rows: [
          tx('a', '2026-12-24', 90, 'lunch', 'cash', '拉麵', {
            'tags': [
              {'id': 't-trip', 'name': '日本旅行'},
              {'id': 't-work', 'name': '可報帳'},
            ],
          }),
        ],
      );
      expect(find.widgetWithText(TxTagLabel, '日本旅行'), findsOneWidget);
      expect(find.widgetWithText(TxTagLabel, '+1'), findsOneWidget);
    });

    testWidgets('按「選取」就能一筆一筆勾，全部取消還留在選取', (tester) async {
      await show(tester);
      await tap(tester, find.text('選取'));
      expect(find.text('已選 0 筆'), findsOneWidget);
      await tap(tester, find.byType(TxRow).first);
      expect(find.text('已選 1 筆'), findsOneWidget);
      await tap(tester, find.byType(TxRow).first);
      expect(find.text('已選 0 筆'), findsOneWidget);
      await tap(tester, find.byTooltip(trKey('uiAppTxSelectEnd')));
      expect(find.text('選取'), findsOneWidget);
    });

    testWidgets('檢視者沒有「選取」', (tester) async {
      await show(tester, readOnly: true);
      expect(find.text('選取'), findsNothing);
    });

    test('期間的說法', () {
      final today = DateTime(2026, 12, 24);
      String? label(int year, int month) =>
          TxFilter.month(DateTime(year, month)).chipLabel(today);
      expect(label(2026, 12), '本月 12/1–12/31');
      expect(label(2026, 11), '上月 11/1–11/30');
      expect(label(2026, 2), '2 月 2/1–2/28');
      expect(label(2025, 2), '2025 年 2 月');
      expect(
        TxFilter.month(DateTime(2026, 12)).chipLabel(DateTime(2027, 1, 3)),
        '上月 2026/12/1–2026/12/31',
      );
    });
  });

  group('帳戶', () {
    List<String> names(WidgetTester tester) => [
      for (final row in tester.widgetList<ApRow>(find.byType(ApRow)))
        if (row.key == null && row.leading != null) row.title,
    ];

    testWidgets('換順序：選項和網頁相同，記在這台裝置', (tester) async {
      final server = acc.AccountServer();
      await acc.show(
        tester,
        server,
        const AccountsScreen(),
        size: const Size(400, 2000),
      );
      expect(names(tester).take(4), ['薪轉戶', '日幣帳戶', '現金', '行動支付']);

      await tap(tester, find.text('依種類'));
      for (final option in ['餘額多到少', '名稱', '調整順序']) {
        expect(find.text(option), findsOneWidget);
      }
      await tap(tester, find.text('調整順序'));
      await tap(tester, find.byTooltip('把「行動支付」移到最上面'));
      // 每動一次就存好了，直接關掉。
      await tap(tester, find.byTooltip(trKey('commonClose')).last);
      expect(names(tester).first, '行動支付');
      expect(find.text('自己排'), findsOneWidget);

      // 重新打開還在。
      await tester.pumpWidget(const SizedBox());
      await open(tester, const AccountsScreen());
      expect(names(tester).first, '行動支付');
      await tap(tester, find.text('自己排'));
      await tap(tester, find.text('餘額多到少'));
      expect(names(tester).first, '薪轉戶');
    });

    testWidgets('從別頁打開的規劃、行事曆、報表只寫是哪一本，不在這裡換', (tester) async {
      final server = acc.AccountServer()
        ..override = (r) =>
            r.url.path == '/api/ledgers' ? reply([_mine, _family()]) : null;
      await acc.show(
        tester,
        server,
        Builder(
          builder: (context) => ApButton(
            label: '打開',
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => const ApScaffold(
                  titleWidget: LedgerPageTitle('規劃'),
                  body: SizedBox(),
                ),
              ),
            ),
          ),
        ),
      );
      await ApiClient.instance.setActiveLedgerId('shared:1');
      await tap(tester, find.text('打開'));
      await acc.wait(tester, 2);
      expect(find.text('規劃'), findsOneWidget);
      expect(find.text('我們家'), findsOneWidget);
      await tap(tester, find.text('我們家'));
      expect(find.text(trKey('ledgerSwitchTitle')), findsNothing);
    });

    testWidgets('用共用帳本時，左上寫著是哪一本', (tester) async {
      final server = acc.AccountServer()
        ..override = (r) =>
            r.url.path == '/api/ledgers' ? reply([_mine, _family()]) : null;
      await acc.show(tester, server, const AccountsScreen());
      await ApiClient.instance.setActiveLedgerId('shared:1');
      await acc.wait(tester, 2);
      expect(find.text('我們家'), findsOneWidget);
      await tap(tester, find.text('我們家'));
      expect(find.text(trKey('ledgerSwitchTitle')), findsOneWidget);
    });
  });

  group('記一筆', () {
    add.setUpAdd();

    testWidgets('記到共用帳本時寫在標題下，個人帳本不寫', (tester) async {
      final server = add.FakeServer(
        on: (method, path, body) =>
            path == '/api/ledgers' ? reply([_mine, _family()]) : null,
      );
      await add.openAdd(tester, server);
      expect(find.byKey(const ValueKey('add-ledger')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await ApiClient.instance.setActiveLedgerId('shared:1');
      await add.openAdd(tester, server);
      expect(find.text('記到我們家'), findsOneWidget);
    });
  });
}
