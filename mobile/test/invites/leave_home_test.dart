// 加入以後的說明只在那本帳的首頁：不管在哪裡加入都回到首頁，換了分頁或帳本就收起來。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/ledger_screen.dart';
import 'package:assetpilot/screens/settings/invite_card.dart';
import 'package:flutter/widgets.dart' show Scrollable;
import 'package:flutter_test/flutter_test.dart';

import '../link_fixture.dart';
import 'invite_answers.dart';

void main() {
  testWidgets('從更多加入、換分頁、換帳本', (tester) async {
    final app = LinkedApp(tester), api = ApiClient.instance;
    app.server.invites = [inviteRow(), inviteRow(id: 'inv2', ledger: '登山社')];
    await app.open(login: true);
    final home = find.byType(DashboardScreen);
    Future<void> tap(Finder what) async {
      await Scrollable.ensureVisible(tester.element(what), alignment: .5);
      await app.settle();
      await tester.tap(what);
      await app.settle();
    }

    Future<void> tab(String name) async {
      await tester.tap(find.text(name).last);
      await app.settle();
    }

    Finder joinOf(String ledger) => find.descendant(
      of: find.ancestor(
        of: find.textContaining('邀請你一起記「$ledger」'),
        matching: find.byType(InviteCard),
      ),
      matching: find.text('加入帳本'),
    );

    // 人在「更多」裡的帳本與成員：加入後回到那本帳的首頁，那裡才看得到帳。
    await tab('更多');
    await tap(find.text('切換帳本'));
    expect(find.byType(LedgerScreen), findsOneWidget);
    await tap(joinOf('我們家'));
    expect(api.activeLedgerId, 'joined-inv1');
    expect(home.hitTestable(), findsOneWidget);
    expect(find.text('你加入「我們家」了').hitTestable(), findsOneWidget);
    expect(app.count(LedgerScreen), 0);

    // 換到別的分頁就算看過了，回來不會還在。
    await tab('更多');
    await tab('首頁');
    expect(home.hitTestable(), findsOneWidget);
    expect(find.text('你加入「我們家」了'), findsNothing);

    // 換到別本也一樣，換回來時不會又出現。
    await tab('更多');
    await tap(find.text('切換帳本'));
    await tap(joinOf('登山社'));
    expect(find.text('你加入「登山社」了'), findsOneWidget);
    await api.setActiveLedgerId('');
    await app.settle();
    expect(find.text('你加入「登山社」了'), findsNothing);
    await api.setActiveLedgerId('joined-inv2');
    await app.settle();
    expect(home.hitTestable(), findsOneWidget);
    expect(find.text('你加入「登山社」了'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });
}
