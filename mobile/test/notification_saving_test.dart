// 存到一半時點通知：存好以後關掉的是表單自己，不是剛打開的通知頁，
// 也不會留下一張看起來還沒存的表單讓人再存一次。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/accounts/account_form.dart';
import 'package:assetpilot/screens/budgets_screen.dart';
import 'package:assetpilot/screens/categories/category_form.dart';
import 'package:assetpilot/screens/plan/goal_form.dart';
import 'package:assetpilot/screens/plan/plan_models.dart';
import 'package:assetpilot/screens/settings/confirm_dialog.dart';
import 'package:assetpilot/screens/settings/edit_sheet.dart';
import 'package:assetpilot/screens/stocks/invest_models.dart' hide Json;
import 'package:assetpilot/screens/stocks/invest_text.dart';
import 'package:assetpilot/screens/stocks/record_page.dart';
import 'package:assetpilot/screens/stocks/trade_form_screen.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:assetpilot/screens/transactions/tx_refs.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'accounts/fixture.dart' show account;
import 'link_fixture.dart';
import 'stocks/invest_rows.dart' show stock;

void main() {
  testWidgets('存到一半點通知，存好後關掉的是表單', (tester) async {
    final app = LinkedApp(tester);
    final tsmc = stock('2330', '台積電', 100, 1000);
    const goal = {
      'id': 'g1',
      'name': '日本旅行',
      'targetAmount': 80000,
      'targetDate': '2027-04-01',
      'updatedAt': 5,
    };
    app.server.others
      ..['/api/accounts'] = ((r) => r.method == 'POST'
          ? {'id': 'new'}
          : [account('pa', '現金', 'cash', 100)])
      ..['/api/categories'] = ((r) => r.method == 'POST'
          ? {'id': 'new'}
          : [
              {'id': 'pc', 'name': '飲食', 'type': 'expense'},
              {'id': 'pc1', 'name': '晚餐', 'type': 'expense', 'parentId': 'pc'},
            ])
      ..['/api/transactions'] = ((r) => r.method == 'POST'
          ? {'id': 'new', 'inserted': true}
          : {'data': <Object>[], 'totalPages': 0})
      ..['/api/goals'] = ((_) => [goal])
      ..['/api/goals/g1'] = ((_) => goal)
      ..['/api/stock-transactions'] = ((r) =>
          r.method == 'POST' ? {'id': 'new'} : <Object>[])
      ..['/api/stock-dividends'] = ((_) => <Object>[]);
    await app.open(login: true);

    // 寫入都先停在這裡，等通知點完才回答。
    late Completer<void> answer;
    ApiClient.testClientFactory = () => MockClient((request) async {
      if (request.method != 'GET') await answer.future;
      return app.server.handle(request);
    });
    final keep = find.byKey(const ValueKey('add-save'));

    /// 按 [save]，點通知，再讓伺服器回答。[form] 要關掉，通知那一頁要留著。
    Future<void> check(Type form, Finder save, {(String, String)? sent}) async {
      expect(app.count(form), 1, reason: '$form 先打開');
      app.server.requests.clear();
      answer = Completer();
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pump(const Duration(milliseconds: 100));
      await app.tap('budget');
      expect(app.count(form), 1, reason: '$form 還在等伺服器');
      expect(find.byType(BudgetsScreen), findsOneWidget, reason: '$form');

      answer.complete();
      await app.settle();
      expect(app.count(form), 0, reason: '$form 存好要關掉');
      expect(find.byType(BudgetsScreen), findsOneWidget, reason: '$form');
      if (sent case (final method, final path)) {
        expect(app.server.to(path, method), hasLength(1), reason: '$form');
      }
      await app.back();
      expect(app.navigator.canPop(), isFalse, reason: '$form');
      await tester.pump(const Duration(seconds: 10));
      await app.settle();
    }

    /// 打開 [page]，回傳它關掉時交出來的東西。
    Future<List<Object?>> push(Widget page) async {
      final results = <Object?>[];
      unawaited(
        app.navigator
            .push<Object?>(MaterialPageRoute(builder: (_) => page))
            .then(results.add),
      );
      await app.settle();
      return results;
    }

    await app.link(
      'assetpilot://transaction/new?type=expense&amount=120&category=晚餐&account=現金',
    );
    await check(
      TransactionFormScreen,
      find.text('存好'),
      sent: ('POST', '/api/transactions'),
    );

    var result = await push(
      GoalFormScreen(refs: await TxRefs.load(), existing: Goal.fromJson(goal)),
    );
    await tester.enterText(find.byType(EditableText).first, '京都旅行');
    await check(
      GoalFormScreen,
      find.byKey(const ValueKey('plan-save')),
      sent: ('PUT', '/api/goals/g1'),
    );
    expect(result.single, contains('京都旅行'));

    result = await push(const CategoryFormScreen(type: 'expense', all: []));
    await tester.enterText(find.byType(EditableText).first, '寵物');
    await check(
      CategoryFormScreen,
      find.byKey(const ValueKey('plan-save')),
      sent: ('POST', '/api/categories'),
    );
    expect(result.single, isA<CategorySaved>());

    result = await push(const AccountFormScreen(accounts: []));
    await tester.enterText(find.byType(EditableText).first, '旅行存款');
    await check(
      AccountFormScreen,
      find.byKey(const ValueKey('account-save')),
      sent: ('POST', '/api/accounts'),
    );
    expect(result, [true]);

    final holding = Holding.fromJson(tsmc);
    result = await push(TradeFormScreen(stocks: [holding], stock: holding));
    for (final (label, digit) in [('ShareCount', '8'), ('PriceEach', '9')]) {
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is NumberBox && w.label == investText(label),
        ),
      );
      await tester.pump();
      await tester.tap(find.text(digit).hitTestable().last);
      await tester.pump();
    }
    await check(
      TradeFormScreen,
      keep,
      sent: ('POST', '/api/stock-transactions'),
    );
    expect(result, [true]);

    var saved = 0;
    unawaited(
      openSheet<void>(
        app.navigator.context,
        (context) => EditSheet(
          page: context,
          title: '改名字',
          submitLabel: '改好了',
          save: () => answer.future,
          onSaved: () => saved++,
          children: const [ApField(label: '名字')],
        ),
      ),
    );
    await app.settle();
    await check(EditSheet, find.text('改好了'));
    expect(saved, 1);

    bool? agreed;
    unawaited(
      askAndRun(
        app.navigator.context,
        Confirmation(title: '離開帳本', action: '離開', run: () => answer.future),
      ).then((value) => agreed = value),
    );
    await app.settle();
    await check(Dialog, find.text('離開'));
    expect(agreed, isTrue);
  });
}
