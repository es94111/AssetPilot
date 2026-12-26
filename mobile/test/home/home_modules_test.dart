// 首頁每一塊的內容、連結和空白說明，和網頁相同。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/accounts/account_form.dart';
import 'package:assetpilot/screens/accounts_screen.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/home/home_goals.dart';
import 'package:assetpilot/screens/home/home_invest.dart';
import 'package:assetpilot/screens/home/home_worth.dart';
import 'package:assetpilot/screens/stocks_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/charts/charts.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fixture.dart';

void main() {
  late FakeHomeServer server;
  final before = find.byTooltip(trKey('dashboardFiltersPreviousMonth'));

  setUp(() async {
    server = FakeHomeServer()..install();
    await ApiClient.instance.setActiveLedgerId('personal:test');
  });

  Future<void> open(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(393, 5000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: const DashboardScreen(preferenceUserId: 'demo'),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  // 只要一筆的那次是問整本帳有沒有交易，不算。
  Map<String, String> listQuery() => server
      .to('/api/transactions')
      .map((request) => request.url.queryParameters)
      .lastWhere((query) => query['limit'] != '1');

  /// 換成只能看的共用帳本。
  Future<void> beViewer() {
    server.others['/api/ledgers'] = (_) => [
      {'id': 'family', 'name': '我們家', 'isShared': true, 'role': 'viewer'},
    ];
    return ApiClient.instance.setActiveLedgerId('family', readOnly: true);
  }

  testWidgets('全部交易：過去的月份只看那個月，本月不帶條件', (tester) async {
    server.past['recent'] = <Object>[];
    server.home['recent'] = <Object>[];
    await open(tester);
    expect(find.text('這個月還沒有交易'), findsOneWidget);
    expect(find.widgetWithText(ApButton, '記一筆'), findsOneWidget);
    await tap(tester, before);
    expect(find.text('這個月沒有交易'), findsOneWidget);
    expect(find.widgetWithText(ApButton, '記一筆'), findsNothing);
    await tap(tester, find.text('全部交易'));
    final query = listQuery();
    expect((query['dateFrom'], query['dateTo']), ('2026-11-01', '2026-11-30'));
    expect(query.containsKey('includedInStats'), isFalse);
  });

  testWidgets('收入一直可以切換，點分類只看那一類的收入', (tester) async {
    server.past['incomeCategories'] = <Object>[];
    await open(tester);
    await tester.tap(find.text('收入'));
    await tester.pumpAndSettle();
    final first = (server.home['incomeCategories'] as List).first as Map;
    await tap(tester, find.text('${first['name']}'));
    final query = listQuery();
    expect(query['type'], 'income');
    expect(query['categoryId'], first['categoryId']);
    expect(query['dateFrom'], '2026-12-01');
    expect(query.containsKey('categorySource'), isFalse);
    await tester.pageBack();
    await tester.pumpAndSettle();
    // 換到沒有收入的月份，切換還在，說明換成收入的。
    await tap(tester, before);
    expect(find.text('記了收入就會出現分類'), findsOneWidget);
    await tap(
      tester,
      find.descendant(
        of: find.byType(ApSegmented<bool>),
        matching: find.text('支出'),
      ),
    );
    expect(find.text('居住'), findsOneWidget);
  });

  testWidgets('上個月沒有的分類寫「上月沒有」，表格寫出占比', (tester) async {
    await open(tester);
    await tap(tester, find.textContaining('其他 3 類'));
    expect(find.text('上月沒有'), findsNWidgets(2)); // 其他、教育
    await tap(tester, find.text('看表格').first);
    expect(find.text('占比'), findsOneWidget);
    expect(find.text('55%'), findsOneWidget); // 居住 19,449 ÷ 35,237
  });

  testWidgets('每日消費：點一天看金額，再點一次看明細；還沒到的說還沒到', (tester) async {
    await open(tester);
    Finder day(int day) => find.descendant(
      of: find.byType(ApHeatmap),
      matching: find.text('$day'),
    );
    expect(find.text('12/24 週四'), findsOneWidget, reason: '先寫今天');
    await tap(tester, day(22));
    // 上面的讀數兩秒後收起來，下面選到的那天留著。
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('12/22 週二'), findsOneWidget);
    expect(find.text('看這天'), findsOneWidget);
    await tap(tester, day(28));
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('還沒到').hitTestable(), findsOneWidget);
    expect(find.text('看這天'), findsNothing);
    expect(server.to('/api/transactions'), isEmpty);
    await tap(tester, day(22));
    await tap(tester, day(22));
    expect(listQuery()['dateFrom'], '2026-12-22');
    expect(listQuery()['dateTo'], '2026-12-22');
  });

  testWidgets('先記好的未來支出算在已花，不寫成固定支出', (tester) async {
    // 到今天花了 35,237，另外先記了月底的 5,000；固定支出 1,200 還沒扣。
    server.home['expense'] = 40237;
    server.home['expenseAfterToday'] = 5000;
    server.home['budget'] = {
      'total': 45000,
      'fixedLeft': 1200,
      'left': 3563,
      'perDay': 450,
    };
    await open(tester);
    expect(find.text('已花 40,237'), findsOneWidget);
    expect(find.text('固定支出先留 1,200'), findsOneWidget);
  });

  testWidgets('沒有固定支出、只有先記好的支出：寫還能花多少', (tester) async {
    server.home['expense'] = 40237;
    server.home['expenseAfterToday'] = 5000;
    server.home['budget'] = {
      'total': 45000,
      'fixedLeft': 0,
      'left': 4763,
      'perDay': 600,
    };
    await open(tester);
    expect(find.text('已花 40,237'), findsOneWidget);
    expect(find.textContaining('固定支出先留'), findsNothing);
    expect(find.text('還能花 4,763'), findsOneWidget);
  });

  testWidgets('先記好的支出已經超出預算：圖上和主數字是同一個金額', (tester) async {
    server.home['expense'] = 40237;
    server.home['expenseAfterToday'] = 5000;
    for (final total in [30000, 40000]) {
      server.home['budget'] = {
        'total': total,
        'fixedLeft': 1200,
        'left': total - 40237 - 1200,
        'perDay': null,
      };
      await open(tester);
      expect(find.text(trKey('uiRouteOverTitle')), findsOneWidget);
      // 標在飛機旁邊，畫在圖上，所以看報讀的那句話。
      final said = '超出預算 ${formatMoney(40237 - total)}';
      expect(
        find.bySemanticsLabel(RegExp('${RegExp.escape(said)}(，|\$)')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('接下來 7 天只列三筆，其他寫還有幾筆', (tester) async {
    server.home['upcoming'] = {
      'days': 7,
      'expense': 500,
      'income': 0,
      'items': [
        for (var i = 1; i <= 5; i++)
          {
            'id': '$i',
            'date': '2026-12-${24 + i}',
            'daysAway': i,
            'title': '第 $i 筆',
            'type': 'expense',
            'amount': 100,
          },
      ],
    };
    await open(tester);
    expect(find.text('5 筆，要付 500'), findsOneWidget);
    expect(find.text('第 3 筆'), findsOneWidget);
    expect(find.text('第 4 筆'), findsNothing);
    expect(find.text('還有 2 筆'), findsOneWidget);
  });

  group('總資產', () {
    testWidgets('寫出多了幾成；沒算進去的點了去補', (tester) async {
      server.home['netWorth']
        ..['unpricedStocks'] = 2
        ..['missingRates'] = ['ISK', 'THB'];
      await open(tester);
      expect(find.text('+50,385'), findsOneWidget);
      expect(find.text('（+2.08%）'), findsOneWidget);
      final card = find.byType(HomeWorthCard);
      Finder link(String text) =>
          find.descendant(of: card, matching: find.text(text));
      await tap(tester, link('不含 2 檔沒有價格的股票'));
      expect(find.byType(StocksScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, link('不含 ISK、THB，還沒有匯率'));
      expect(find.byType(AccountsScreen), findsOneWidget);
    });

    testWidgets('什麼都沒有時可以新增帳戶，檢視者只看到說明', (tester) async {
      server.home['netWorth'] = {'total': 0, 'cash': 0, 'stocks': 0, 'debt': 0};
      await open(tester);
      expect(find.text('加入帳戶，就能看到總共有多少'), findsOneWidget);
      await tap(tester, find.text('新增帳戶'));
      expect(find.byType(AccountFormScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await beViewer();
      await tester.pumpAndSettle();
      expect(find.text('加入帳戶，就能看到總共有多少'), findsOneWidget);
      expect(find.text('新增帳戶'), findsNothing);
    });

    testWidgets('只有這個月的紀錄就不比；走勢讀不到可以再試', (tester) async {
      final points = server.netWorth['points'] as List;
      for (final point in points.take(points.length - 1)) {
        (point as Map)['total'] = 0;
      }
      server.broken.add('/api/net-worth');
      await open(tester);
      await tester.pump(const Duration(seconds: 3)); // 讀取失敗會重試一次
      await tester.pumpAndSettle();
      expect(find.text('走勢暫時讀不到'), findsOneWidget);
      server.broken.clear();
      await tap(tester, find.text('再試一次'));
      expect(find.text('下個月就能看到和上月底的差別'), findsOneWidget);
    });
  });

  group('打開投資與目標', () {
    setUp(() => server.home['layout']['hidden'] = <String>[]);

    testWidgets('投資：最大的三檔，算不出來的另外寫', (tester) async {
      await open(tester);
      final card = find.byType(HomeInvestCard);
      Finder inside(String text) => find.descendant(
        of: card,
        matching: find.textContaining(text, findRichText: true),
      );
      // 586,000＋412,000＋114,000＋61,000，沒有匯率的 Microsoft 不算。
      expect(inside('1,173,000'), findsOneWidget);
      expect(inside('不含 2 檔'), findsOneWidget);
      double top(String name) => tester.getTopLeft(inside(name)).dy;
      expect(top('台積電'), lessThan(top('元大台灣50')));
      expect(top('元大台灣50'), lessThan(top('Apple')));
      expect(inside('元大美債'), findsNothing);
      expect(inside('Microsoft'), findsNothing);
    });

    testWidgets('回應不是持股資料時是讀不到，不是沒有持股', (tester) async {
      server.others['/api/stocks'] = (_) => {'ok': true};
      await open(tester);
      expect(find.text('加入持股，就能看到市值和損益'), findsNothing);
      expect(find.text('這一塊暫時讀不到'), findsOneWidget);
    });

    testWidgets('目標：最急的在前面，寫出差多少，其他寫還有幾個', (tester) async {
      Json goal(String name, String date, [Json more = const {}]) => {
        'id': name,
        'name': name,
        'targetAmount': 1000,
        'contributedAmount': 400,
        'remainingAmount': 600,
        'progressPercent': 40.9,
        'daysRemaining': 30,
        'targetDate': date,
        ...more,
      };
      server.others['/api/goals'] = (_) => [
        goal('完成的', '2026-01-01', {'achieved': true}),
        goal('照進度的', '2027-01-23'),
        goal('落後的', '2027-06-01', {'behind': true, 'shortfallAmount': 150}),
        goal('過期的', '2026-11-30', {'overdue': true}),
      ];
      await open(tester);
      final card = find.byType(HomeGoalsCard);
      final names = tester
          .widgetList<Text>(
            find.descendant(of: card, matching: find.byType(Text)),
          )
          .map((text) => text.data ?? '')
          .where((text) => text.endsWith('的'))
          .toList();
      expect(names, ['過期的', '落後的', '照進度的']);
      for (final text in ['已過 2026/11/30', '進度少 150', '還有 30 天', '還有 1 個目標']) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.text('還差 600'), findsNWidgets(3));
      expect(find.text('40%'), findsNWidgets(3), reason: '無條件捨去');
    });
  });

  testWidgets('沒有分類的打開那個月的，收入支出都列', (tester) async {
    server.past['todo'] = {
      'invoices': 0,
      'uncategorized': 3,
      'recurring': 0,
      'shortfall': null,
    };
    await open(tester);
    await tap(tester, before);
    await tap(tester, find.text('3 筆沒有分類'));
    final query = listQuery();
    expect(query['categoryId'], '__uncategorized__');
    expect((query['dateFrom'], query['dateTo']), ('2026-11-01', '2026-11-30'));
    expect(query['includedInStats'], '1');
    expect(query.containsKey('type'), isFalse);
  });

  testWidgets('檢視者只提醒餘額，不叫他去處理改不了的', (tester) async {
    server.home['todo'] = {
      'invoices': 6,
      'uncategorized': 3,
      'recurring': 1,
      'shortfall': {'date': '2027-01-05', 'balance': -3200},
    };
    await beViewer();
    await open(tester);
    expect(find.text('1/5 帳戶餘額可能不夠'), findsOneWidget);
    expect(find.textContaining('還有 3 件'), findsNothing);
    expect(find.byTooltip('待處理，1 件'), findsOneWidget);
  });

  testWidgets('還沒讀到時按鈴鐺：說讀不到並可以再試，不說沒有要處理的事', (tester) async {
    server.broken.add('/api/home');
    await open(tester);
    await tap(tester, find.byTooltip(trKey('uiAppHomeTodo')));
    expect(find.text(trKey('uiShellTodoEmpty')), findsNothing);
    expect(find.text(trKey('uiAppHomeFailed')), findsOneWidget);
    server.broken.clear();
    await tap(tester, find.text(trKey('uiAppRetry')).last);
    expect(find.text(trKey('uiAppHomeFailed')), findsNothing);
    expect(
      find.descendant(of: find.byType(ApSheet), matching: find.text('去確認')),
      findsOneWidget,
    );
  });

  testWidgets('模組都關掉時說怎麼打開', (tester) async {
    server.home['layout']['hidden'] = [
      ...server.home['layout']['order'] as List,
    ];
    await open(tester);
    expect(find.textContaining('模組都關掉了'), findsOneWidget);
    expect(find.text('本月支出'), findsOneWidget, reason: '總資產關掉，改放支出');
  });
}
