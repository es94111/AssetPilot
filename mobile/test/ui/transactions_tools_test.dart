// 交易清單的排序與標籤條件。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/transactions/tx_filter.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'tx_fixture.dart';
import 'tx_tools_kit.dart';

void main() {
  test('條件的參數名稱和網頁的網址相同，換日期不會弄丟排序與標籤條件', () {
    const filter = TxFilter(
      type: 'expense',
      categoryId: 'food',
      exact: true,
      reportShare: true,
      statsOnly: true,
      accountId: 'card',
      tagIds: ['a', 'b'],
      everyTag: true,
      keyword: ' 咖啡 ',
      sort: 'amount_desc',
    );
    final next = filter.withDates(DateTime(2026, 2), DateTime(2026, 2, 28));
    expect(next.query, {
      'sort': 'amount_desc',
      'type': 'expense',
      'dateFrom': '2026-02-01',
      'dateTo': '2026-02-28',
      'accountId': 'card',
      'categoryId': 'food',
      'categoryMatch': 'exact',
      'categorySource': 'report',
      'keyword': '咖啡',
      'includedInStats': '1',
      'tagIds': 'a,b',
      'tagMode': 'all',
    });
    final cleared = filter.copyWith(tagIds: const []);
    expect(cleared.query.containsKey('tagMode'), isFalse);
    expect(cleared.copyWith(tagIds: ['a']).everyTag, isFalse);
    // 排序不算條件，空的清單才會說這個月還沒有交易。
    expect(const TxFilter(sort: 'amount_asc').narrowed, isFalse);
  });

  testWidgets('依金額排序：不分日期、每一列自己寫日期，一鍵拿掉', (tester) async {
    final server = TxServer(
      rows: [
        ...TxServer.sample(),
        tx('old', '2025-11-02', 95, 'lunch', 'cash', '去年的'),
      ],
    );
    await show(
      tester,
      server,
      page: const TransactionsScreen(initialFilter: TxFilter()),
    );
    expect(find.byType(ApDateHeader), findsWidgets);
    await sortBy(tester, '金額由大到小');
    expect(server.lastQuery['sort'], 'amount_desc');
    expect(find.byType(ApDateHeader), findsNothing);
    // 同一天的不連在一起，順序照伺服器給的。
    expect(shown(tester), [
      'salary', 'out', 'rent', 'hotel', 'market', 'ramen', 'dumpling', //
      'coffee', 'old', 'fee', 'egg', 'tea', 'metro',
    ]);
    expect(find.text('12/24 · 午餐 · 現金回饋卡'), findsOneWidget);
    expect(find.text('12/23 · 轉帳'), findsOneWidget);
    expect(find.text('2025/11/2 · 午餐 · 錢包'), findsOneWidget);
    // 排在最前面，不用滑就看得到。
    expect(chip('金額由大到小').hitTestable(), findsOneWidget);
    expect(find.text('更多'), findsOneWidget, reason: '排序不算條件');

    // 打開面板記得選過的，清除條件也會拿掉。
    await openMore(tester);
    expect(
      tester.widget<ApSelect<String>>(find.byType(ApSelect<String>)).value,
      'amount_desc',
    );
    await press(tester, find.text('清除條件'));
    expect(
      tester.widget<ApSelect<String>>(find.byType(ApSelect<String>)).value,
      '',
    );
    await press(tester, find.byTooltip('關閉'));

    await remove(tester, '金額由大到小');
    expect(server.lastQuery['sort'], 'date_desc');
    expect(find.byType(ApDateHeader), findsWidgets);
    expect(shown(tester).first, 'metro');
  });

  testWidgets('日期由舊到新時照樣一天一張卡，多選中換排序會先放掉選取', (tester) async {
    final server = TxServer();
    await show(tester, server);
    await tester.longPress(find.text('便當'));
    await tester.pumpAndSettle();
    expect(find.text('已選 1 筆'), findsOneWidget);
    await sortBy(tester, '日期由舊到新');
    expect(find.text('已選 1 筆'), findsNothing);
    expect(server.lastQuery['sort'], 'date_asc');
    expect(shown(tester).first, 'rent');
    expect(shown(tester).last, 'egg');
    final dates = tester
        .widgetList<ApDateHeader>(find.byType(ApDateHeader))
        .map((header) => header.date.day);
    expect(dates, [5, 21, 22, 23, 24]);
  });

  testWidgets('排序後往下捲，後面幾頁用同樣的排序；慢的舊回應不會蓋掉', (tester) async {
    final server = TxServer(rows: many(120));
    await show(tester, server, size: const Size(400, 850));
    await sortBy(tester, '金額由大到小');
    expect(shown(tester).first, 'row119');
    for (var i = 0; i < 4; i++) {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -20000));
      await tester.pumpAndSettle();
    }
    expect(server.lastQuery['page'], '3');
    expect(server.lastQuery['sort'], 'amount_desc');
    expect(shown(tester).last, 'row0');

    // 舊條件的回應最後才到。
    final slow = Completer<void>();
    final quick = ApiClient.testClientFactory!;
    ApiClient.testClientFactory = () => MockClient((request) async {
      if (request.url.queryParameters['sort'] == 'date_desc') {
        await slow.future;
      }
      return http.Response.fromStream(
        await quick().send(http.Request(request.method, request.url)),
      );
    });
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 40000));
    await tester.pumpAndSettle();
    await remove(tester, '金額由大到小');
    await sortBy(tester, '金額由小到大');
    expect(shown(tester).first, 'row0');
    slow.complete();
    await tester.pumpAndSettle();
    expect(shown(tester).first, 'row0');
    expect(shown(tester)[1], 'row1');
  });

  testWidgets('標籤：選兩個才問要其中一個還是每個都有，寫法和網頁相同', (tester) async {
    final both = [TxServer.tags[0], TxServer.tags[1]];
    final server = TxServer(
      rows: [
        ...TxServer.sample(),
        tx('both', '2026-12-04', 77, 'lunch', 'card', '兩個都有', {'tags': both}),
      ],
    );
    await show(tester, server);
    await openMore(tester);
    await press(tester, chip('家用'));
    expect(find.text('每個都有'), findsNothing);
    await press(tester, chip('日本旅行'));
    await press(tester, find.text('套用'));
    expect(server.lastQuery['tagIds'], 't-home,t-trip');
    expect(server.lastQuery.containsKey('tagMode'), isFalse);
    expect(shown(tester), ['market', 'hotel', 'both']);
    expect(chip('家用 或 日本旅行'), findsOneWidget);
    expect(find.text('更多（1）'), findsOneWidget);

    // 按那一顆就能改。
    await press(tester, find.text('家用 或 日本旅行'));
    await press(tester, find.text('每個都有'));
    await press(tester, find.text('套用'));
    expect(server.lastQuery['tagMode'], 'all');
    expect(shown(tester), ['both']);
    expect(chip('家用 和 日本旅行'), findsOneWidget);

    // 只剩一個時不用再問。
    await press(tester, find.text('家用 和 日本旅行'));
    await press(tester, chip('日本旅行').last);
    expect(find.text('每個都有'), findsNothing);
    await press(tester, find.text('套用'));
    expect(chip('家用'), findsOneWidget);
    await remove(tester, '家用');
    expect(server.lastQuery.containsKey('tagIds'), isFalse);
    expect(server.lastQuery.containsKey('tagMode'), isFalse);
  });

  testWidgets('標籤名稱讀不到時寫有幾個', (tester) async {
    final server = TxServer()
      ..override = (request) =>
          request.url.path == '/api/tags' ? reply({'error': 'x'}, 500) : null;
    await show(
      tester,
      server,
      page: const TransactionsScreen(
        initialFilter: TxFilter(tagIds: ['t-home', 't-trip']),
      ),
    );
    expect(chip('2 個標籤'), findsOneWidget);
  });

  for (final (width, scale) in [(360.0, 1.0), (360.0, 2.0), (834.0, 1.0)]) {
    testWidgets('寬 $width、字級 $scale：排序與標籤都放得下，按得到', (tester) async {
      final handle = tester.ensureSemantics();
      await show(
        tester,
        TxServer(rows: [...TxServer.sample(), ...TxServer.extreme()]),
        size: Size(width, 1400),
        textScale: scale,
        page: const TransactionsScreen(
          initialFilter: TxFilter(
            sort: 'amount_desc',
            tagIds: ['t-home', 't-trip', 't-work'],
          ),
        ),
      );
      expect(button('匯出').hitTestable(), findsOneWidget);
      expect(button('選取').hitTestable(), findsOneWidget);
      expect(chip('金額由大到小').hitTestable(), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await openMore(tester);
      await tester.ensureVisible(find.text('每個都有'));
      await tester.pumpAndSettle();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      handle.dispose();
    });
  }
}
