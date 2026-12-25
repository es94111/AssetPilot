// 第 67 次審查：交易清單、明細與小工具的問題。每個測試證明一個問題，修好後應該全部通過。
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/transaction_detail_screen.dart';
import 'package:assetpilot/screens/transactions/tx_filter.dart';
import 'package:assetpilot/screens/transactions/tx_list.dart';
import 'package:assetpilot/screens/transactions/tx_refs.dart';
import 'package:assetpilot/screens/transactions/tx_row.dart';
import 'package:assetpilot/screens/transactions/tx_source.dart';
import 'package:assetpilot/screens/transactions/tx_store.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'ui/tx_fixture.dart';

Finder _row(String id) =>
    find.byWidgetPredicate((widget) => widget is TxRow && widget.tx.id == id);

Future<void> _show(WidgetTester tester, TxServer server, Widget page) async {
  tester.view
    ..physicalSize = const Size(400, 1400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await server.install();
  await tester.pumpWidget(MaterialApp(home: page));
  await tester.pumpAndSettle();
}

/// 長按選一筆，按底部的刪除並確認。
Future<void> _deleteRow(WidgetTester tester, String id) async {
  await tester.longPress(_row(id));
  await tester.pumpAndSettle();
  await tester.tap(find.text(trKey('commonDelete')).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(trKey('commonDelete')).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('一起還台幣卡和美元卡：每一列是付款帳戶扣的錢，美元卡另外寫還了多少美元', (tester) async {
    final server = TxServer();
    server.override = (request) =>
        request.url.path == '/api/credit-card-repayment-summaries/sum'
        ? reply({
            'id': 'sum',
            'date': '2026-12-02',
            'fromAccount': {'id': 'bank', 'name': '薪轉戶', 'currency': 'TWD'},
            'totalAmount': 5000,
            'inputMode': 'total',
            'createdAt': '2026-12-02T04:00:00.000Z',
            'stale': false,
            'allocations': [
              {
                'cardId': 'a',
                'cardName': '現金回饋卡',
                'cardCurrency': 'TWD',
                'amount': 4091,
                'amountInCardCurrency': 4091,
                'status': 'intact',
              },
              {
                'cardId': 'b',
                'cardName': '旅行卡',
                'cardCurrency': 'USD',
                'amount': 909,
                'amountInCardCurrency': 28.41,
                'status': 'intact',
              },
            ],
          })
        : null;
    await _show(
      tester,
      server,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => txShowRepayment(context, 'sum'),
          child: const Text('打開'),
        ),
      ),
    );
    await tester.tap(find.text('打開'));
    await tester.pumpAndSettle();
    expect(find.textContaining('5,000'), findsOneWidget);
    expect(find.text('4,091'), findsOneWidget);
    expect(find.text('909'), findsOneWidget);
    expect(find.textContaining('28.41'), findsOneWidget);
    expect(find.textContaining('US\$909'), findsNothing);
  });

  testWidgets('修改外幣刷卡的備註，自己填過的手續費不能被改掉', (tester) async {
    final server = TxServer();
    server.override = (request) => request.url.path == '/api/accounts'
        ? reply([
            for (final account in TxServer.accounts)
              {...account, if (account['id'] == 'card') 'overseasFeeRate': 1.5},
          ])
        : request.method == 'PUT'
        ? reply({'ok': true})
        : null;
    final hotel = server.rows.firstWhere((row) => row['id'] == 'hotel');
    // 手續費 88 元記在另一筆；交易本身的 fxFee 在伺服器固定是 0。
    await _show(
      tester,
      server,
      TransactionDetailScreen(transaction: Txn.fromJson(hotel)),
    );
    await tester.tap(find.text(trKey('uiAppTxEdit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-save')));
    await tester.pumpAndSettle();
    final sent = server.to('PUT', '/api/transactions/hotel');
    expect(sent, hasLength(1));
    // 沒有帶手續費時，伺服器會用卡片的費率重算。
    expect(jsonDecode(sent.single.body), containsPair('fxFee', 88));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('要刪的那筆已被別的裝置刪掉時，清單要更新，也不能只顯示英文 NotFound', (tester) async {
    final server = TxServer();
    await _show(tester, server, const TransactionsScreen());
    server.override = (request) {
      if (!request.url.path.endsWith('/batch-delete')) return null;
      server.rows = [
        for (final row in server.rows)
          if (row['id'] != 'metro') row,
      ];
      return reply({'error': 'NotFound', 'missingId': 'metro'}, 404);
    };
    await _deleteRow(tester, 'metro');
    expect(find.text('NotFound'), findsNothing);
    expect(_row('metro'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('刪除時沒收到回應，其實已經刪掉：清單要重新讀取，不能說沒有存', (tester) async {
    final server = TxServer();
    await _show(tester, server, const TransactionsScreen());
    server.override = (request) {
      if (!request.url.path.endsWith('/batch-delete')) return null;
      server.rows = [
        for (final row in server.rows)
          if (row['id'] != 'metro') row,
      ];
      throw const SocketException('timeout');
    };
    await _deleteRow(tester, 'metro');
    expect(_row('metro'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('App 開著過了月底，回來時清單要換到新的月份', (tester) async {
    final server = TxServer();
    await _show(tester, server, const TransactionsScreen());
    expect(server.lastQuery['dateFrom'], '2026-12-01');
    txTodayOverride = DateTime(2027, 1, 1);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(server.lastQuery['dateFrom'], '2027-01-01');
  });

  testWidgets('載入 1,000 筆時，只建立畫面附近的列', (tester) async {
    final server = TxServer(rows: []);
    await _show(tester, server, const SizedBox());
    final start = DateTime(2026, 12, 24);
    final store = TxStore(const TxFilter())
      ..loaded = true
      ..loading = false
      ..total = 1000
      ..items = [
        for (var i = 0; i < 1000; i++)
          Txn.fromJson(
            tx(
              'r$i',
              txYmd(DateTime(start.year, start.month, start.day - i ~/ 10)),
              100,
              'lunch',
              'card',
              '第 $i 筆',
            ),
          ),
      ];
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TxList(
            store: store,
            refs: TxRefs.empty,
            header: const [],
            selected: const {},
            current: null,
            readOnly: false,
            monthly: false,
            onRefresh: () async {},
            onOpen: (_) {},
            onSelect: (_) {},
            onCategory: (_) {},
            onDelete: (_) {},
            onFilter: (_) {},
          ),
        ),
      ),
    );
    final built = find.byType(TxRow, skipOffstage: false).evaluate().length;
    final watch = Stopwatch()..start();
    // 選一筆、載入下一頁、任何更新都會走這條路。
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    store.notifyListeners();
    await tester.pump();
    debugPrint('建立了 $built 列，更新一次 ${watch.elapsedMilliseconds} 毫秒');
    expect(built, lessThan(100));
  });
}
