// 第五輪改過的畫面，各種寬度、深色、字級 200%、iPhone 與 Android 都畫一次，
// 平常檢查不溢出，設了 AP_SHOTS 才存圖。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/accounts/accounts_store.dart'
    show parseAccounts;
import 'package:assetpilot/screens/accounts/repay_screen.dart';
import 'package:assetpilot/screens/accounts_screen.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:assetpilot/screens/transactions/tx_row.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'accounts/fixture.dart' as acc;
import 'add/add_harness.dart' as add;
import 'entry/more_fixture.dart' show morePage, signIn;
import 'home/fixture.dart' as home;
import 'ui/shots.dart';
import 'ui/tx_fixture.dart';

const _w430 = Device('w430', TargetPlatform.android, Size(430, 932), 40, 24);

const _looks = [
  (Device.narrow, Brightness.light, 1.0),
  (Device.narrow, Brightness.light, 2.0),
  (Device.iphone, Brightness.light, 1.0),
  (Device.iphone, Brightness.dark, 1.0),
  (_w430, Brightness.dark, 1.0),
  (Device.tablet, Brightness.light, 1.0),
];

const _ledgers = [
  {
    'id': 'personal:me',
    'name': 'Personal',
    'isShared': false,
    'isPersonal': true,
    'role': 'owner',
    'memberCount': 1,
  },
  {
    'id': 'shared:1',
    'name': '我們家',
    'isShared': true,
    'isPersonal': false,
    'role': 'editor',
    'memberCount': 2,
  },
];

void main() {
  tearDown(() => ApiClient.instance.clearActiveLedger());

  Future<void> scene(
    WidgetTester tester,
    String name,
    Widget Function() page, {
    Future<void> Function()? act,
    List<(Device, Brightness, double)> looks = _looks,
  }) async {
    for (final (device, brightness, scale) in looks) {
      await shoot(
        tester,
        name,
        device,
        page(),
        brightness: brightness,
        textScale: scale,
        act: () async {
          await tester.pumpAndSettle();
          await act?.call();
          await tester.pumpAndSettle();
        },
      );
    }
  }

  Future<void> tapText(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target.first);
    await tester.pumpAndSettle();
    await tester.tap(target.first, warnIfMissed: false);
    await tester.pumpAndSettle();
  }

  testWidgets('首頁', (tester) async {
    final server = home.FakeHomeServer()..install();
    (server.home['netWorth'] as Map)['debt'] = -12450;
    server.others['/api/ledgers'] = (_) => _ledgers;
    await ApiClient.instance.setActiveLedgerId('shared:1');
    Widget page() => DashboardScreen(onLedgerChanged: () {});
    await scene(tester, 'home', page);
    await scene(
      tester,
      'home-lower',
      page,
      act: () async {
        await tapText(tester, find.textContaining(RegExp(r'^其他 \d 類$')));
        await tester.ensureVisible(find.text('信用卡欠款'));
      },
    );
    await scene(
      tester,
      'home-end',
      page,
      act: () => tester.ensureVisible(find.text('編輯首頁')),
    );
  });

  testWidgets('新帳號', (tester) async {
    final server = home.FakeHomeServer()..install();
    server.home.addAll({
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
      'netWorth': {'total': 0, 'cash': 0, 'stocks': 0, 'debt': 0},
      'todo': {'invoices': 0, 'uncategorized': 0, 'recurring': 0},
    });
    await scene(tester, 'home-new', () => const DashboardScreen());
    await TxServer(rows: []).install();
    await scene(tester, 'tx-new', () => const TransactionsScreen());
  });

  testWidgets('交易', (tester) async {
    final server = TxServer();
    for (final (index, row) in server.rows.indexed.take(3)) {
      row['tags'] = [
        {'id': 't-trip', 'name': '日本旅行'},
        if (index == 1) {'id': 't-work', 'name': '可報帳'},
      ];
    }
    server.override = (r) =>
        r.url.path == '/api/ledgers' ? reply(_ledgers) : null;
    await server.install();
    await ApiClient.instance.setActiveLedgerId('shared:1');
    await scene(tester, 'tx', () => const TransactionsScreen());
    await scene(
      tester,
      'tx-select',
      () => const TransactionsScreen(),
      act: () async {
        await tapText(tester, find.text('選取'));
        await tapText(tester, find.byType(TxRow));
      },
    );
    server.rows = [tx('old', '2026-11-03', 90, 'lunch', 'cash', '便當')];
    await scene(tester, 'tx-empty', () => const TransactionsScreen());
  });

  testWidgets('帳戶與還款', (tester) async {
    final server = acc.AccountServer()
      ..override = (r) => r.url.path == '/api/ledgers' ? reply(_ledgers) : null;
    await server.install();
    await ApiClient.instance.setActiveLedgerId('shared:1');
    await scene(tester, 'accounts', () => const AccountsScreen());
    await scene(
      tester,
      'accounts-sort',
      () => const AccountsScreen(),
      act: () => tapText(tester, find.byKey(const ValueKey('accounts-sort'))),
    );
    await scene(
      tester,
      'accounts-arrange',
      () => const AccountsScreen(),
      act: () async {
        await tapText(tester, find.byKey(const ValueKey('accounts-sort')));
        await tapText(tester, find.text('調整順序'));
      },
    );
    server.byId('card')['lastCyclePayment'] = 5030;
    await scene(
      tester,
      'repay',
      () => RepayScreen(accounts: parseAccounts(server.accounts)),
    );
    await scene(
      tester,
      'repay-one',
      () => RepayScreen(
        accounts: parseAccounts(server.accounts),
        start: parseAccounts(server.accounts).firstWhere((a) => a.id == 'card'),
      ),
    );
  });

  testWidgets('更多', (tester) async {
    await signIn(tester, ledgerId: 'home');
    await scene(tester, 'more', morePage);
  });

  group('記一筆', () {
    add.setUpAdd();
    testWidgets('共用帳本', (tester) async {
      final server = add.FakeServer(
        on: (method, path, body) =>
            path == '/api/ledgers' ? reply(_ledgers) : null,
      );
      ApiClient.testClientFactory = server.client;
      await ApiClient.instance.setActiveLedgerId('shared:1');
      await scene(tester, 'add', () => const TransactionFormScreen());
      await scene(
        tester,
        'add-accounts',
        () => const TransactionFormScreen(),
        act: () => tapText(tester, find.byKey(const ValueKey('add-account'))),
      );
    });
  });
}
