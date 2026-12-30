// 交易清單的操作：合計、自動載入、篩選、搜尋、左滑、多選。
import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:assetpilot/models.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/screens/transaction_detail_screen.dart';
import 'package:assetpilot/screens/transactions/tx_filter.dart';
import 'package:assetpilot/screens/transactions/tx_header.dart';
import 'package:assetpilot/screens/transactions/tx_list.dart';
import 'package:assetpilot/screens/transactions/tx_refs.dart';
import 'package:assetpilot/screens/transactions/tx_row.dart';
import 'package:assetpilot/screens/transactions/tx_store.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:assetpilot/ui/nav_bar.dart';
import 'package:assetpilot/ui/shell.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'tx_fixture.dart';

const _batch = '/api/transactions/batch-';

Finder row(String id) =>
    find.byWidgetPredicate((widget) => widget is TxRow && widget.tx.id == id);

/// 捲到看得到、按得到這一列。
Future<void> reveal(WidgetTester tester, String id) async {
  await tester.dragUntilVisible(
    row(id),
    find.byType(CustomScrollView),
    const Offset(0, -150),
  );
  await tester.ensureVisible(row(id));
  await tester.pumpAndSettle();
}

Finder inTotals(String text) =>
    find.descendant(of: find.byType(TxTotals), matching: find.text(text));

Future<void> show(
  WidgetTester tester,
  TxServer server, {
  bool readOnly = false,
  Size size = const Size(400, 850),
  Widget page = const TransactionsScreen(),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await server.install(readOnly: readOnly);
  await tester.pumpWidget(MaterialApp(home: page));
  await tester.pumpAndSettle();
}

Json bodyOf(TxServer server, String action) =>
    jsonDecode(server.to('POST', '$_batch$action').last.body) as Json;

double offset(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position
    .pixels;

/// 很多天、很多頁的資料。
List<Json> many(int count) => [
  for (var i = 0; i < count; i++)
    tx(
      'row$i',
      '2026-12-${(24 - i ~/ 8).toString().padLeft(2, '0')}',
      100 + i,
      'lunch',
      'card',
      '第 $i 筆',
    ),
];

void main() {
  testWidgets('合計用伺服器對全部結果的計算，換條件跟著換', (tester) async {
    final server = TxServer(rows: many(120));
    await show(tester, server);
    // 第一頁只有 50 筆，合計要是 120 筆的總和。
    expect(server.lastQuery['summary'], '1');
    expect(server.lastQuery['dateFrom'], '2026-12-01');
    expect(server.lastQuery['dateTo'], '2026-12-31');
    expect(inTotals('−19,140'), findsNWidgets(2)); // 支出與結餘

    server.rows = TxServer.sample();
    await tester.tap(find.widgetWithText(ApChip, '帳戶'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('行動支付').last);
    await tester.pumpAndSettle();
    expect(server.lastQuery['accountId'], 'pay');
    expect(server.lastQuery['page'], '1');
    expect(inTotals('−247'), findsNWidgets(2));

    // 標籤上的 ✕ 拿掉這個條件。
    await tester.tap(
      find.descendant(
        of: find.ancestor(
          of: find.text('行動支付').first,
          matching: find.byType(ApChip),
        ),
        matching: find.byIcon(ApIcons.x),
      ),
    );
    await tester.pumpAndSettle();
    expect(server.lastQuery.containsKey('accountId'), isFalse);
  });

  testWidgets('往下捲自動載入下一頁，不跳動；失敗時可以再試', (tester) async {
    final server = TxServer(rows: many(120));
    await show(tester, server);
    expect(server.to('GET', '/api/transactions'), hasLength(1));
    // 筆數寫在清單上面，還沒往下捲就知道全部有幾筆。
    expect(find.text('共 120 筆'), findsOneWidget);

    var fail = true;
    server.override = (request) =>
        fail && request.url.queryParameters['page'] == '2'
        ? reply({'error': 'x'}, 500)
        : null;
    final scroll = find.byType(CustomScrollView);
    await tester.drag(scroll, const Offset(0, -9000));
    await tester.pumpAndSettle();
    expect(find.text('後面的交易沒有讀到'), findsOneWidget);
    expect(row('row49'), findsOneWidget, reason: '已經讀到的要留著');

    fail = false;
    final before = offset(tester);
    await tester.tap(find.text('再試一次'));
    await tester.pumpAndSettle();
    expect(offset(tester), before);
    for (var i = 0; i < 4; i++) {
      await tester.drag(scroll, const Offset(0, -9000));
      await tester.pumpAndSettle();
    }
    expect(row('row119'), findsOneWidget);
    expect(server.lastQuery['page'], '3');
  });

  testWidgets('搜尋停 300 毫秒才查，注音還沒選字時不查', (tester) async {
    final server = TxServer();
    await show(tester, server);
    await tester.tap(find.byTooltip('搜尋'));
    await tester.pumpAndSettle();
    final count = server.requests.length;

    await tester.enterText(find.byType(TextField), '拉');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.enterText(find.byType(TextField), '拉麵');
    await tester.pump(const Duration(milliseconds: 299));
    expect(server.requests, hasLength(count));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(server.requests, hasLength(count + 1));
    expect(server.lastQuery['keyword'], '拉麵');
    expect(row('ramen'), findsOneWidget);
    expect(row('metro'), findsNothing);

    // 輸入法還在組字。
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '拉麵ㄉㄧ',
        selection: TextSelection.collapsed(offset: 4),
        composing: TextRange(start: 2, end: 4),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(server.requests, hasLength(count + 1));

    // 本月找不到時，可以直接改找全部期間。
    await tester.enterText(find.byType(TextField), '相機');
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    await tester.tap(find.text('找全部期間'));
    await tester.pumpAndSettle();
    expect(server.lastQuery['keyword'], '相機');
    expect(server.lastQuery.containsKey('dateFrom'), isFalse);
  });

  testWidgets('更多裡的類型、計入統計、標籤與日期都會送出', (tester) async {
    final server = TxServer();
    await show(tester, server);
    // 期間寫得比較長，「更多」要往左滑。
    await tester.ensureVisible(find.text('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(ApSegmented<String>),
        matching: find.text('支出'),
      ),
    );
    await tester.tap(find.widgetWithText(ApChip, '家用'));
    await tester.tap(find.byType(ApSwitchRow));
    await tester.pump();
    await tester.tap(find.byIcon(ApIcons.x).last); // 清掉結束日期
    await tester.pump();
    await tester.tap(find.text('套用'));
    await tester.pumpAndSettle();
    expect(server.lastQuery['type'], 'expense');
    expect(server.lastQuery['tagIds'], 't-home');
    expect(server.lastQuery['includedInStats'], '1');
    expect(server.lastQuery['dateFrom'], '2026-12-01');
    expect(server.lastQuery.containsKey('dateTo'), isFalse);
    expect(find.text('更多（3）', skipOffstage: false), findsOneWidget);
    // 只看支出時，收入與結餘沒有意義。
    expect(inTotals('支出'), findsOneWidget);
    expect(inTotals('收入'), findsNothing);
  });

  testWidgets('左滑再用力也只露出按鈕，刪除前說清楚會一起刪什麼', (tester) async {
    final server = TxServer();
    await show(tester, server);
    await reveal(tester, 'hotel');
    await tester.fling(row('hotel'), const Offset(-390, 0), 5000);
    await tester.pumpAndSettle();
    expect(server.to('POST', '${_batch}delete'), isEmpty);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('改分類'), findsOneWidget);

    await tester.tap(find.text('刪除'));
    await tester.pumpAndSettle();
    expect(find.text('刪除「日本旅行訂金」？'), findsOneWidget);
    final message = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(Text),
          ),
        )
        .map((text) => text.data)
        .join('\n');
    for (final part in ['12/21', '−¥28,000', '手續費 −NT\$88', '無法復原']) {
      expect(message, contains(part));
    }
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(server.to('POST', '${_batch}delete'), isEmpty);

    await tester.fling(row('hotel'), const Offset(-390, 0), 5000);
    await tester.pumpAndSettle();
    await tester.tap(find.text('刪除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刪除').last);
    await tester.pumpAndSettle();
    expect(bodyOf(server, 'delete'), {
      'ids': ['hotel'],
      'expected_updated_at': {'hotel': 1000},
    });
    expect(row('hotel'), findsNothing);
    expect(row('fee'), findsNothing);
  });

  testWidgets('接連刪兩筆：第一筆還在收，第二筆也刪掉了，兩筆都不會跑回來', (tester) async {
    final server = TxServer(rows: many(6));
    await show(tester, server);
    final list = tester.state<TxListState>(find.byType(TxList));
    final done = <int>[];
    Txn at(String id) => tester.widget<TxRow>(row(id)).tx;
    final first = at('row0'), second = at('row1');
    unawaited(list.collapse([first]).then((_) => done.add(1)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    unawaited(list.collapse([second]).then((_) => done.add(2)));
    await tester.pump();
    expect(row('row0'), findsNothing, reason: '前一批直接拿掉，不會又出現');
    expect(done, [1], reason: '前一次要有結束，多選的按鈕才會恢復');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(row('row1'), findsNothing);
    expect(row('row2'), findsOneWidget);
    expect(done, [1, 2]);
  });

  testWidgets('長按進多選，改分類時說明略過幾筆，只送出能改的', (tester) async {
    final server = TxServer();
    await show(tester, server);
    await tester.longPress(row('dumpling'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing, reason: '長按不再是刪除');
    await tester.tap(row('egg'));
    await reveal(tester, 'out');
    await tester.tap(row('out'));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionDetailScreen), findsNothing);
    expect(find.text('已選 3 筆'), findsOneWidget);
    // 轉帳不算進合計。
    expect(find.text('−252'), findsWidgets);

    await tester.tap(find.text('改分類'));
    await tester.pumpAndSettle();
    expect(find.textContaining('會改 2 筆。'), findsOneWidget);
    expect(find.textContaining('略過 1 筆轉帳或手續費'), findsOneWidget);
    await tester.tap(find.text('晚餐'));
    await tester.pumpAndSettle();
    expect(bodyOf(server, 'update'), {
      'ids': ['dumpling', 'egg'],
      'fields': {'categoryId': 'dinner'},
      'expected_updated_at': {'dumpling': 1000, 'egg': 1000},
    });
    expect(find.text('已選 3 筆'), findsNothing);
  });

  testWidgets('多選刪除寫明筆數、金額與連動', (tester) async {
    final server = TxServer();
    await show(tester, server);
    await tester.longPress(row('dumpling'));
    await tester.pumpAndSettle();
    for (final id in ['out', 'market', 'hotel']) {
      await reveal(tester, id);
      await tester.tap(row(id));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('刪除'));
    await tester.pumpAndSettle();
    expect(find.text('刪除 4 筆交易？'), findsOneWidget);
    for (final part in [
      '支出 3 筆 −NT\$6,536',
      '轉帳 1 筆',
      '轉出和轉入兩邊會一起刪除',
      '1 筆手續費',
      '2 張照片',
      '綁定的發票會留著',
      '無法復原',
    ]) {
      expect(find.textContaining(part), findsOneWidget, reason: part);
    }
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    // 返回鍵先離開多選，不離開頁面。
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('已選'), findsNothing);
    expect(find.byType(TransactionsScreen), findsOneWidget);
  });

  testWidgets('別的裝置先改過時，不覆蓋並重新讀取', (tester) async {
    final server = TxServer();
    await show(tester, server);
    server.override = (request) => request.url.path == '${_batch}delete'
        ? reply({'error': 'conflict'}, 409)
        : null;
    final count = server.to('GET', '/api/transactions').length;
    await tester.drag(row('egg'), const Offset(-200, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刪除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刪除').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('剛在別的地方改過'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(server.to('GET', '/api/transactions').length, greaterThan(count));
    expect(row('egg'), findsOneWidget);
  });

  testWidgets('唯讀帳本不能左滑、不能多選，明細沒有修改的按鈕', (tester) async {
    final server = TxServer();
    await show(tester, server, readOnly: true);
    expect(find.text('唯讀'), findsOneWidget);
    await tester.drag(row('egg'), const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(find.text('刪除'), findsNothing);
    await tester.longPress(row('egg'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已選', skipOffstage: false), findsNothing);
    // 按久一點也只是點開明細。
    expect(find.byType(TransactionDetailScreen), findsOneWidget);
    for (final label in ['編輯這筆', '再記一筆', '加標籤']) {
      expect(find.text(label), findsNothing);
    }
    expect(find.byTooltip('刪除'), findsNothing);
  });

  testWidgets('看完明細返回時停在原位', (tester) async {
    final server = TxServer(rows: many(60));
    await show(tester, server);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pumpAndSettle();
    final before = offset(tester);
    final count = server.to('GET', '/api/transactions').length;
    await tester.tap(find.byType(TxRow).hitTestable().at(2));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionDetailScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(offset(tester), before);
    expect(server.to('GET', '/api/transactions'), hasLength(count));
  });

  testWidgets('平板左邊清單、右邊明細，刪除後右邊清空', (tester) async {
    final server = TxServer();
    await show(tester, server, size: const Size(834, 1100));
    expect(find.textContaining('明細會顯示在這裡'), findsOneWidget);
    await tester.tap(row('egg'));
    await tester.pumpAndSettle();
    expect(find.byType(TxDetailView), findsOneWidget);
    expect(row('egg'), findsOneWidget);
    await tester.tap(find.byTooltip('刪除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刪除').last);
    await tester.pumpAndSettle();
    expect(row('egg'), findsNothing);
    expect(find.textContaining('明細會顯示在這裡'), findsOneWidget);
  });

  testWidgets('5,000 筆時只重建看得到的列，捲過的地方回來不跳動', (tester) async {
    tester.view.physicalSize = const Size(400, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final start = DateTime(2026, 12, 24);
    final store = TxStore(const TxFilter())
      ..loaded = true
      ..loading = false
      ..total = 5000
      ..items = [
        for (var i = 0; i < 5000; i++)
          Txn.fromJson(
            tx(
              'r$i',
              txYmd(DateTime(start.year, start.month, start.day - i ~/ 7)),
              100,
              'lunch',
              'card',
              // 有些名稱會佔兩行，每一天的高度不一樣。
              i % 5 == 0 ? '名稱很長的店 $i ' * 5 : '第 $i 筆',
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
    Future<int> update() async {
      store.items = [...store.items];
      final watch = Stopwatch()..start();
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      store.notifyListeners();
      await tester.pump();
      return watch.elapsedMicroseconds;
    }

    // 測試用的是邊跑邊編譯的版本，先熱身再量。
    for (var i = 0; i < 20; i++) {
      await update();
    }
    final times = [for (var i = 0; i < 9; i++) await update()]..sort();
    debugPrint('5,000 筆更新一次 ${times[4] / 1000} 毫秒');
    // 時間會受同時在跑的測試影響，只印出來看；要擋的是建立了幾列。
    expect(
      find.byType(TxRow, skipOffstage: false).evaluate().length,
      lessThan(40),
    );

    // 往下捲很遠再捲回來，每一列都要在原本的位置。
    final scroll = find.byType(CustomScrollView);
    await tester.drag(scroll, const Offset(0, -1500));
    await tester.pump();
    final seen = {
      for (final element in find.byType(TxRow).hitTestable().evaluate())
        (element.widget as TxRow).tx.id: tester
            .getTopLeft(find.byWidget(element.widget))
            .dy,
    };
    expect(seen, isNotEmpty);
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: scroll, matching: find.byType(Scrollable)).first,
        )
        .position;
    final before = position.pixels;
    for (var i = 0; i < 40; i++) {
      position.jumpTo(position.pixels + 700);
      await tester.pump();
    }
    while (position.pixels > before) {
      position.jumpTo((position.pixels - 300).clamp(before, double.infinity));
      await tester.pump();
    }
    for (final MapEntry(key: id, value: top) in seen.entries) {
      expect(tester.getTopLeft(row(id)).dy, closeTo(top, .5), reason: id);
    }
  });

  testWidgets('清單留在上個月時不動，沒選過日期才跟著換月', (tester) async {
    final server = TxServer();
    await show(tester, server);
    await reveal(tester, 'salary');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pumpAndSettle();
    await tester.tap(find.text('看 11 月'));
    await tester.pumpAndSettle();
    expect(server.lastQuery['dateFrom'], '2026-11-01');
    txTodayOverride = DateTime(2027);
    // 隔天再打開 App。
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(server.lastQuery['dateFrom'], '2026-11-01');
  });

  testWidgets('刪除後完全連不上：說不確定，連上後清單和帳上一致', (tester) async {
    final server = TxServer();
    await show(tester, server);
    var down = false;
    server.override = (request) {
      if (request.url.path == '${_batch}delete') {
        down = true;
        server.rows = [
          for (final row in server.rows)
            if (row['id'] != 'egg') row,
        ];
      }
      if (down) throw const SocketException('timeout');
      return null;
    };
    await tester.drag(row('egg'), const Offset(-200, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刪除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刪除').last);
    // 讀取失敗會在兩秒後自動再試一次，都不行才下結論。
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('不確定'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    expect(row('egg'), findsOneWidget);

    down = false;
    final online = ConnectivityService.instance.isOnline;
    online.value = false;
    online.value = true;
    await tester.pumpAndSettle();
    expect(row('egg'), findsNothing);
  });

  testWidgets('多選時蓋住底部導覽，切到別的分頁就收起', (tester) async {
    await TxServer().install();
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final selected = ValueNotifier('transactions');
    addTearDown(selected.dispose);
    final navigators = {
      for (final id in apSectionIds) id: GlobalKey<NavigatorState>(),
    };
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder(
          valueListenable: selected,
          builder: (context, id, _) => ApShell(
            selected: id,
            pinned: const ['transactions', 'stocks'],
            navigators: navigators,
            pageBuilder: (id) => id == 'transactions'
                ? const TransactionsScreen()
                : const SizedBox(),
            onSelected: (id) => selected.value = id,
            onAdd: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await reveal(tester, 'metro');
    final top = tester.getTopLeft(row('metro')).dy;
    await tester.longPress(row('metro'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(row('metro')).dy, top, reason: '清單不能跳動');
    expect(find.byType(ApNavBar).hitTestable(), findsNothing);
    expect(find.text('改分類').hitTestable(), findsOneWidget);

    selected.value = 'stocks';
    await tester.pumpAndSettle();
    expect(find.text('改分類').hitTestable(), findsNothing);
    expect(find.byType(ApNavBar).hitTestable(), findsOneWidget);
  });

  /// 篩選帳戶。
  Future<void> pickAccount(WidgetTester tester, String name) async {
    await tester.tap(find.widgetWithText(ApChip, '帳戶'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(name).last);
    await tester.pumpAndSettle();
  }

  Finder inRow(String id, String text) =>
      find.descendant(of: row(id), matching: find.text(text));

  for (final legacy in [false, true]) {
    testWidgets('${legacy ? '舊的伺服器回兩筆時，' : ''}一筆轉帳只列一次，筆數也只算一筆', (
      tester,
    ) async {
      final server = TxServer()..legacy = legacy;
      await show(tester, server, size: const Size(400, 1600));
      expect(server.lastQuery['mergeTransfers'], '1');
      expect(find.text('薪轉戶 → 現金回饋卡'), findsOneWidget);
      expect(inRow('out', '20,000'), findsOneWidget);
      expect(find.text('共 12 筆'), findsOneWidget);

      // 刪掉看得到的那一筆，兩邊都不見。
      await tester.drag(row('out'), const Offset(-200, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('刪除'));
      await tester.pumpAndSettle();
      expect(find.text('刪除「薪轉戶 → 現金回饋卡」？'), findsOneWidget);
      expect(find.textContaining('轉出和轉入兩邊會一起刪除'), findsOneWidget);
      await tester.tap(find.text('刪除').last);
      await tester.pumpAndSettle();
      expect(bodyOf(server, 'delete')['ids'], ['out']);
      expect(find.text('薪轉戶 → 現金回饋卡'), findsNothing);
      expect(find.text('共 11 筆'), findsOneWidget);
    });
  }

  testWidgets('只看一個帳戶時，轉帳寫出那個帳戶是進是出', (tester) async {
    final server = TxServer();
    await show(tester, server);
    await pickAccount(tester, '薪轉戶');
    expect(inRow('out', '−20,000'), findsOneWidget);
    await tester.longPress(row('out'));
    await tester.pumpAndSettle();
    await reveal(tester, 'rent');
    await tester.tap(row('rent'));
    await tester.pumpAndSettle();
    // 清單寫了 −20,000，合計就要算進去。
    expect(find.text('−38,000'), findsOneWidget);
    await tester.tap(find.byTooltip('結束多選'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('薪轉戶').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('現金回饋卡').last);
    await tester.pumpAndSettle();
    expect(inRow('in', '+20,000'), findsOneWidget);
    expect(row('out'), findsNothing);
  });

  testWidgets('多選改日期，轉帳只送看得到的那一筆，並說明兩邊一起改', (tester) async {
    final server = TxServer();
    await show(tester, server);
    await tester.longPress(row('egg'));
    await tester.pumpAndSettle();
    await reveal(tester, 'out');
    await tester.tap(row('out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('改日期'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('21').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.text('把 2 筆改到 12/21？'), findsOneWidget);
    expect(find.textContaining('轉帳的兩邊會一起改'), findsOneWidget);
    await tester.tap(find.text('改日期').last);
    await tester.pumpAndSettle();
    expect(bodyOf(server, 'update'), {
      'ids': ['egg', 'out'],
      'fields': {'date': '2026-12-21'},
      'expected_updated_at': {'egg': 1000, 'out': 1000},
    });
    expect(
      server.rows.firstWhere((row) => row['id'] == 'in')['date'],
      '2026-12-21',
    );
  });

  testWidgets('平板右邊開著轉入那一筆時，拿掉篩選或多選刪除都對得上', (tester) async {
    final server = TxServer();
    await show(tester, server, size: const Size(834, 1100));
    await pickAccount(tester, '現金回饋卡');
    await tester.tap(row('in'));
    await tester.pumpAndSettle();
    expect(find.byType(TxDetailView), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ApChip, '現金回饋卡'),
        matching: find.byIcon(ApIcons.x),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<TxRow>(row('out')).current, isTrue);
    expect(find.byType(TxDetailView), findsOneWidget);

    await tester.longPress(row('out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刪除').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('刪除').last);
    await tester.pumpAndSettle();
    expect(row('out'), findsNothing);
    expect(find.textContaining('明細會顯示在這裡'), findsOneWidget);
  });

  testWidgets('刪轉帳沒收到回應時，確認帳上已經沒有才說刪掉了', (tester) async {
    final server = TxServer();
    await show(tester, server);
    server.override = (request) {
      if (request.url.path != '${_batch}delete') return null;
      server.rows = [
        for (final row in server.rows)
          if (row['id'] != 'out' && row['id'] != 'in') row,
      ];
      throw const SocketException('timeout');
    };
    await tester.drag(row('out'), const Offset(-200, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刪除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刪除').last);
    await tester.pumpAndSettle();
    expect(find.text('已刪除'), findsOneWidget);
    expect(find.text('薪轉戶 → 現金回饋卡'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });
}
