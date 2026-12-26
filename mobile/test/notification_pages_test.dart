// 在共用帳本開著頁面時點通知：換回個人帳本後，舊的頁面不能留著，
// 不然按刪除或再記一筆會改到個人帳本。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/app.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/accounts/account_detail.dart';
import 'package:assetpilot/screens/budgets_screen.dart';
import 'package:assetpilot/screens/categories_screen.dart';
import 'package:assetpilot/screens/ledger_title.dart';
import 'package:assetpilot/screens/stock_settings_screen.dart';
import 'package:assetpilot/screens/stocks/stock_body.dart';
import 'package:assetpilot/screens/transaction_detail_screen.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'accounts/fixture.dart' show account;
import 'link_fixture.dart';
import 'stocks/invest_rows.dart' show stock;

void main() {
  testWidgets('點通知換回個人帳本時，共用帳本的頁面都關掉', (tester) async {
    final app = LinkedApp(tester);
    final api = ApiClient.instance;
    bool family(http.Request r) => r.headers.values.contains('family');
    const dinner = {
      'id': 'f1',
      'type': 'expense',
      'amount': 777,
      'date': '2026-12-20',
      'note': '家裡聚餐',
      'accountId': 'fa',
      'categoryId': 'fc',
      'updatedAt': 5,
    };
    app.server.others
      ..['/api/transactions/f1'] = ((_) => dinner)
      ..['/api/accounts'] = ((r) => [
        family(r)
            ? account('fa', '家裡現金', 'cash', 5000)
            : account('pa', '我的現金', 'cash', 100),
      ])
      ..['/api/stocks'] = ((r) => {
        'stocks': [if (family(r)) stock('2330', '台積電', 100, 1000, profit: 500)],
        'portfolioSummary': <String, Object>{},
      })
      ..['/api/categories'] = ((r) => [
        if (family(r))
          {'id': 'fc', 'name': '家裡餐費', 'type': 'expense', 'yearCount': 3},
      ]);
    await app.open(ledger: 'family');

    /// 點通知，看 [gone] 有沒有關掉，再回到原本的地方。
    Future<void> check(String name, List<Type> gone) async {
      for (final page in gone) {
        expect(app.count(page), 1, reason: '$name 先打開 $page');
      }
      app.server.requests.clear();
      await app.tap('budget');
      expect(find.byType(BudgetsScreen), findsOneWidget, reason: name);
      expect(api.isPersonalLedger, isTrue, reason: name);
      await app.back();
      expect(app.navigator.canPop(), isFalse, reason: name);
      for (final page in gone) {
        expect(app.count(page), 0, reason: '$name 要關掉 $page');
      }
      expect(
        app.server.requests.where((r) => r.method != 'GET'),
        isEmpty,
        reason: name,
      );
      await tester.pump(const Duration(seconds: 6));
      await api.setActiveLedgerId('family');
      await app.settle();
    }

    void openDetail() => app.navigator.push<void>(
      MaterialPageRoute(
        builder: (_) =>
            TransactionDetailScreen(transaction: Txn.fromJson(dinner)),
      ),
    );

    openDetail();
    await app.settle();
    await check('交易明細', [TransactionDetailScreen]);

    openDetail();
    await app.settle();
    await tester.tap(find.byIcon(ApIcons.trash2));
    await app.settle();
    expect(find.textContaining('家裡聚餐'), findsWidgets);
    await check('正在問要不要刪除', [TransactionDetailScreen]);
    expect(find.textContaining('家裡聚餐'), findsNothing);

    await tester.tap(find.text('帳戶').last);
    await app.settle();
    await tester.tap(find.text('家裡現金').first);
    await app.settle();
    await check('帳戶明細', [AccountDetailView]);

    await tester.tap(find.text('更多').last);
    await app.settle();
    await tester.tap(find.text('投資').last);
    await app.settle();
    await tester.tap(find.textContaining('台積電').first);
    await app.settle();
    await check('個股', [StockPage]);

    app.navigator.push<void>(
      MaterialPageRoute(builder: (_) => const StockSettingsScreen()),
    );
    await app.settle();
    await check('沒改過的股票設定', [StockSettingsScreen]);

    // 分頁裡面打開的頁面也一樣。
    await tester.tap(find.text('更多').last);
    await app.settle();
    await tester.tap(find.text('分類').last);
    await app.settle();
    final categories = tester.state<NavigatorState>(
      find
          .ancestor(
            of: find.byType(CategoriesScreen),
            matching: find.byType(Navigator),
          )
          .first,
    );
    final opened = app.count(TransactionsScreen);
    categories.push<void>(
      MaterialPageRoute(
        builder: (_) => const TransactionsScreen(initialCategoryId: 'fc'),
      ),
    );
    await app.settle();
    expect(app.count(TransactionsScreen), opened + 1);
    await check('分類與它的交易', [CategoriesScreen]);
    expect(app.count(TransactionsScreen), opened);

    openLedgerSwitcher(tester.element(find.byType(HomeShell)));
    await app.settle();
    expect(find.text('管理帳本'), findsOneWidget);
    await check('換帳本的面板', []);
    expect(find.text('管理帳本'), findsNothing);
  });
}
