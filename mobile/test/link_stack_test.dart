// 由連結打開的頁面還開著時，又來一個連結：要看得到新的頁面，不越疊越多，也不丟掉填到一半的。
import 'package:assetpilot/screens/accounts_screen.dart';
import 'package:assetpilot/screens/budgets_screen.dart';
import 'package:assetpilot/screens/ledger_screen.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'link_fixture.dart';

void main() {
  testWidgets('頁面開著時點下一則通知、按小工具或邀請連結', (tester) async {
    final app = LinkedApp(tester);
    await app.open();

    await app.tap('accounts');
    expect(find.byType(AccountsScreen), findsOneWidget);
    await app.tap('budget');
    expect(find.byType(BudgetsScreen), findsOneWidget);
    await app.tap('budget');
    await app.tap('accounts');
    expect(find.byType(AccountsScreen), findsOneWidget);
    expect(app.count(BudgetsScreen), 0);
    await app.back();
    expect(app.navigator.canPop(), isFalse, reason: '按一次就回到原本的地方');

    // 連按兩則：後按的在上面。
    app
      ..send('assetpilot://notification/budget?tap=a')
      ..send('assetpilot://notification/accounts?tap=b');
    await app.settle();
    expect(find.byType(AccountsScreen), findsOneWidget);
    await app.back();
    expect(app.navigator.canPop(), isFalse);

    // 小工具打開的記帳填到一半，點通知不能弄丟。
    const widget = 'assetpilot://transaction/new?type=expense&amount=120';
    await app.link(widget);
    expect(find.byType(TransactionFormScreen), findsOneWidget);
    final form = tester.state(find.byType(TransactionFormScreen));
    await app.tap('accounts');
    expect(find.byType(AccountsScreen), findsOneWidget);
    await app.tap('budget');
    expect(find.byType(BudgetsScreen), findsOneWidget);
    await app.back();
    expect(tester.state(find.byType(TransactionFormScreen)), same(form));

    // 同一個小工具再按一次，留著原本那張；換一種才另外打開。
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2100)),
    );
    await app.link(widget);
    expect(tester.state(find.byType(TransactionFormScreen)), same(form));
    expect(app.count(TransactionFormScreen), 1);
    await app.link('assetpilot://transaction/new?type=income');
    expect(app.count(TransactionFormScreen), 2);
    await app.back();
    expect(tester.state(find.byType(TransactionFormScreen)), same(form));

    // 邀請連結也不會因為開著別的頁面就沒有反應。
    await app.link('assetpilot://ledger/invite?token=abc');
    expect(find.byType(LedgerScreen), findsOneWidget);
    await app.back();
    await app.back();
    expect(app.navigator.canPop(), isFalse);

    // 關掉以後，小工具可以再用。
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2100)),
    );
    await app.link(widget);
    expect(find.byType(TransactionFormScreen), findsOneWidget);
    await app.back();
  });
}
