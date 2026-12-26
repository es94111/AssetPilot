// 年度月表的操作：展開、看一列十二個月、看交易、共用帳本、等收盤價、隱藏金額。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/info_board/info_board_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'board_fixture.dart';

void main() {
  late BoardServer server;

  Future<void> open(
    WidgetTester tester, {
    List<Json>? boards,
    Size size = const Size(400, 2600),
    String ledger = 'personal:test',
  }) async {
    server = BoardServer(boards ?? [webBoard()])..start();
    await ApiClient.instance.setActiveLedgerId(ledger);
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() => setAmountsHidden(false));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: const InfoBoardScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder inRow(String id, String text) => find.descendant(
    of: find.byKey(ValueKey('board-$id')),
    matching: find.text(text),
  );

  testWidgets('先說存下多少，再給兩張表的每一個數字', (tester) async {
    await open(tester, size: const Size(1200, 2000));
    expect(find.text(trKey('uiBoardSaved', {'year': 2026})), findsOneWidget);
    expect(find.text(trKey('uiBoardRate', {'rate': '50%'})), findsOneWidget);
    expect(find.text('+2,000'), findsOneWidget);
    expect(find.text('−1,000'), findsOneWidget);
    for (final (id, texts) in [
      ('income', ['1,000', '0', '2,000', '100%']),
      ('expense/餐飲', ['300', '100', '400', '800', '80%']),
      ('net', ['500', '−100', '600', '1,000']),
      ('saving', ['50%', '60%']),
      ('asset/銀行', ['1,500', '2,000', '1,700', '200', '13%']),
      ('debt', ['300', '200', '100', '−200', '−67%']),
      ('worth', ['1,200', '1,800', '1,600', '400', '33%']),
      ('growth', ['50%', '−11%']),
    ]) {
      for (final text in texts) {
        expect(inRow(id, text), findsWidgets, reason: '$id $text');
      }
    }
    // 收入有股利時要說清楚，銀行寫成帳戶頁的說法。
    expect(find.text(trKey('uiBoardDividendNote')), findsOneWidget);
    expect(find.text('銀行帳戶'), findsOneWidget);
    expect(
      find.text(trKey('uiBoardPricesMissing', {'months': '1 月'})),
      findsOneWidget,
    );
    expect(find.text('1月＊'), findsOneWidget);
  });

  testWidgets('手機一打開就看得到最近的月份，月份停在最上面', (tester) async {
    await open(tester, boards: [demoBoard()], size: const Size(393, 852));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pumpAndSettle();
    final head = tester.getRect(find.text('12月').first);
    expect(head.right, lessThan(393 - 16));
    expect(head.top, lessThan(140));
    // 名稱旁邊第一個看得到的月份是完整的，不會露出半個數字。
    final name = tester.getRect(find.text('項目').hitTestable().last);
    final scroll = tester.getRect(
      find.byKey(ValueKey('board-scroll-${trKey('uiBoardFlow')}')),
    );
    final texts = find.descendant(
      of: find.byKey(const ValueKey('board-expense/居住')),
      matching: find.textContaining(','),
    );
    final line = scroll.left + 116;
    expect(name.left, scroll.left + 16);
    expect(texts, findsWidgets);
    for (final element in texts.evaluate()) {
      final rect = tester.getRect(find.byWidget(element.widget));
      expect(rect.left < line && rect.right > line, isFalse, reason: '$rect');
    }
  });

  testWidgets('父分類可以展開，也可以全部展開', (tester) async {
    await open(tester);
    expect(find.text('午餐'), findsNothing);
    await tester.tap(find.text('餐飲'));
    await tester.pumpAndSettle();
    expect(find.text('午餐'), findsOneWidget);
    await tester.tap(find.text(trKey('uiBoardExpand')).last);
    await tester.pumpAndSettle();
    expect(find.text('薪轉戶'), findsOneWidget);
    await tester.tap(find.text(trKey('uiBoardCollapse')).last);
    await tester.pumpAndSettle();
    expect(find.text('薪轉戶'), findsNothing);
  });

  testWidgets('按數字看十二個月，再看那個月的交易', (tester) async {
    await open(tester, size: const Size(1200, 2000));
    await tester.tap(inRow('expense/餐飲', '800'));
    await tester.pumpAndSettle();
    expect(
      find.text(trKey('uiBoardFlowLabel', {'year': 2026})),
      findsOneWidget,
    );
    await tester.tap(find.text('3月').last);
    await tester.pumpAndSettle();
    final query = server.to('/api/transactions').last.url.queryParameters;
    expect(query, {
      ...query,
      'type': 'expense',
      'categoryId': 'food',
      'categorySource': 'report',
      'includedInStats': '1',
      'dateFrom': '2026-03-01',
      'dateTo': '2026-03-31',
    });
  });

  testWidgets('正在看共用帳本時照樣是個人的月表，但不連到別本帳的交易', (tester) async {
    await open(tester, ledger: 'family', size: const Size(1200, 2000));
    final request = server.to('/api/reports').single;
    expect(
      request.headers.keys.map((key) => key.toLowerCase()),
      isNot(contains(ApiClient.ledgerHeader.toLowerCase())),
    );
    await tester.tap(inRow('expense/餐飲', '800'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3月').last);
    await tester.pumpAndSettle();
    expect(server.to('/api/transactions'), isEmpty);
    expect(
      find.text(trKey('uiBoardFlowLabel', {'year': 2026})),
      findsOneWidget,
    );
  });

  testWidgets('收盤價還在查時說明，查好會自己更新', (tester) async {
    await open(
      tester,
      boards: [
        {
          ...webBoard(),
          'pricesPending': true,
          'incompleteMonths': [0, 1, 2],
        },
        webBoard(),
      ],
    );
    expect(
      find.text(trKey('uiBoardPricesPending', {'months': '1～3 月'})),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(server.reads, 2);
    expect(
      find.text(trKey('uiBoardPricesMissing', {'months': '1 月'})),
      findsOneWidget,
    );
  });

  testWidgets('查收盤價時斷線，說好會自動更新就會再試', (tester) async {
    await open(
      tester,
      boards: [
        {...webBoard(), 'pricesPending': true},
        webBoard(),
      ],
    );
    server.down = true;
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    server.down = false;
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    expect(server.reads, 2);
  });

  testWidgets('隱藏金額時表格、圖和報讀都沒有數字，百分比照常', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    await setAmountsHidden(true);
    await tester.pumpAndSettle();
    final texts = [
      for (final text in tester.widgetList<Text>(find.byType(Text)))
        '${text.data ?? text.textSpan?.toPlainText()} ${text.semanticsLabel}',
    ].join('\n');
    expect(texts, isNot(matches(RegExp(r'\d,\d{3}'))));
    expect(texts, contains('80%'));
    expect(
      find.bySemanticsLabel(RegExp('^餐飲，3月 金額已隱藏，合計 金額已隱藏，占比 80%')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('報讀念出名稱、本月、合計與占比', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    expect(find.bySemanticsLabel('餐飲，3月 400，合計 800，占比 80%'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('沒有紀錄時給下一步；看共用帳本時不教人記到別本', (tester) async {
    final empty = {...webBoard(), 'hasRecordedData': false};
    await open(tester, boards: [empty]);
    expect(find.text(trKey('uiBoardEmpty')), findsOneWidget);
    expect(find.text(trKey('uiHomeWelcomeAdd')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await open(tester, boards: [empty], ledger: 'family');
    expect(find.text(trKey('uiHomeWelcomeAdd')), findsNothing);
  });

  testWidgets('讀不到時說明原因，再試一次就好', (tester) async {
    server = BoardServer([webBoard()])..start();
    server.down = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: const InfoBoardScreen(),
      ),
    );
    // 讀不到時會自己先重試一次。
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text(trKey('uiAppRetry')), findsOneWidget);
    server.down = false;
    await tester.tap(find.text(trKey('uiAppRetry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('board-net')), findsWidgets);
  });
}
