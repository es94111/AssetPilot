// 記到一半點了邀請的連結：加入以後表單還在、存回原本那本，關掉後看到新的帳本。
import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/accounts_screen.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/ledger_screen.dart';
import 'package:assetpilot/screens/settings/invite_card.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../link_fixture.dart';
import 'invite_answers.dart';

void main() {
  testWidgets('從連結加入，蓋在下面、填到一半的記帳不會不見', (tester) async {
    final app = LinkedApp(tester), api = ApiClient.instance;
    final server = app.server;
    const page = 'https://asset.shao.one/settings/ledgers';
    server
      ..links[mailToken] = linkOf(inviteRow())
      ..others['/api/accounts'] = ((_) => [
        {'id': 'mine', 'name': '我的現金', 'currency': 'TWD', 'category': 'cash'},
      ])
      ..others['/api/categories'] = ((_) => [
        {'id': 'food', 'name': '餐飲', 'type': 'expense', 'isParent': true},
        {'id': 'lunch', 'name': '午餐', 'type': 'expense', 'parentId': 'food'},
      ])
      ..others['/api/transactions'] = ((r) => r.method == 'POST'
          ? {'id': 'new'}
          : {'data': <Object>[], 'totalPages': 0});
    await app.open(ledger: 'personal:evan', login: true);

    // 正在看舊帳本的帳戶頁，上面記到一半，這時點了信裡的連結。
    await app.tap('accounts');
    expect(find.byType(AccountsScreen), findsOneWidget);
    await app.link('assetpilot://transaction/new?type=expense&amount=120');
    final form = tester.state(find.byType(TransactionFormScreen));
    await app.link('$page?invite=$mailToken');
    await tester.tap(find.text('加入帳本'));
    await app.settle();

    // 下面有填到一半的表單：留在這一頁說一聲，不讓表單突然冒出來。
    expect(api.activeLedgerId, 'joined-inv1');
    expect(find.byType(LedgerScreen), findsOneWidget);
    expect(find.text('你加入「我們家」了'), findsOneWidget);
    expect(find.byType(InviteCard), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('ledger-joined-inv1')),
        matching: find.text('現在用這本'),
      ),
      findsOneWidget,
    );
    expect(app.count(AccountsScreen), 0, reason: '舊帳本的頁面不能留著改到新的');

    // 返回就是那張表單，寫著會記到哪一本，下面沒有提示擋住「存好」。
    await tester.pump(const Duration(seconds: 1));
    await app.back();
    expect(tester.state(find.byType(TransactionFormScreen)), same(form));
    expect(find.text('記到個人帳本'), findsOneWidget);

    // 存的時候還是記到原本那本。
    await tester.tap(find.byKey(const ValueKey('add-category-lunch')));
    await app.settle();
    server.requests.clear();
    await tester.tap(find.byKey(const ValueKey('add-save')));
    await app.settle();
    final saved = server.to('/api/transactions', 'POST').single;
    expect(saved.headers[ApiClient.ledgerHeader], 'personal:evan');
    expect(jsonDecode(saved.body), containsPair('amount', 120));

    // 表單關掉以後就是新帳本的首頁，說明還在。
    expect(find.byType(DashboardScreen), findsOneWidget);
    expect(app.navigator.canPop(), isFalse);
    expect(find.text('你加入「我們家」了'), findsWidgets);
    expect(find.text('看有誰'), findsOneWidget);
    expect(api.activeLedgerId, 'joined-inv1');

    // 又點一次同一個連結：已經加入了，直接打開。
    await tester.pump(const Duration(seconds: 10));
    await tester.tap(find.byTooltip('關閉'));
    await app.settle();
    await api.setActiveLedgerId('');
    await app.settle();
    await app.later();
    await app.link('$page?invite=$mailToken');
    expect(find.text('你已經在這本帳裡'), findsOneWidget);
    await tester.tap(find.text('打開這本帳'));
    await app.settle();
    expect(api.activeLedgerId, 'joined-inv1');
    expect(app.navigator.canPop(), isFalse);
    expect(find.text('看有誰'), findsNothing, reason: '不是剛加入，不用再說明');
    await tester.pump(const Duration(seconds: 10));
  });
}
