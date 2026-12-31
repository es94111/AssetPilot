// 同一支手機換人登入：上一個人的邀請、加入後的說明，都不能留給下一個人看到。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/ledger_invites.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/entry/guide_player.dart';
import 'package:assetpilot/screens/home/home_start_card.dart';
import 'package:assetpilot/screens/login_screen.dart';
import 'package:assetpilot/screens/settings/invite_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import '../home/start_answers.dart';
import '../link_fixture.dart';
import 'invite_answers.dart';

void main() {
  testWidgets('登出以後換人登入', (tester) async {
    final app = LinkedApp(tester), server = app.server;
    final home = find.byType(DashboardScreen), card = find.byType(InviteCard);
    const accept = '/api/ledgers/invitations/accept';
    server.invites = [inviteRow()];
    await app.open(login: true);
    server.others['/api/auth/logout'] = (_) => {'ok': true};
    Future<void> signOut() async {
      await tester.runAsync(ApiClient.instance.logout);
      await app.written();
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(LedgerInvites.instance.count, 0);
    }

    // 甲按了加入，剛好斷線：不確定有沒有加入，卡片留著可以再按一次。
    await app.gate();
    expect(card, findsOneWidget);
    server.broken.add(accept);
    await tester.tap(find.text('加入帳本'));
    await app.settle();
    server.invites = [];
    await LedgerInvites.instance.refresh(force: true);
    await app.settle();
    expect(card, findsOneWidget, reason: '結果還不知道，重讀以後也留著');

    // 登出，換乙登入：看不到甲的那一份。
    await signOut();
    await app.later();
    await app.signIn();
    await app.settle();
    expect(home, findsOneWidget);
    expect(card, findsNothing);
    expect(find.textContaining('我們家'), findsNothing);

    // 乙加入了一本，還沒看說明就登出。丙登入後不會看到「你加入……了」。
    server.broken.clear();
    server.invites = [inviteRow(id: 'inv2', ledger: '登山社')];
    await LedgerInvites.instance.refresh(force: true);
    await app.settle();
    await tester.tap(find.text('加入帳本'));
    await app.settle();
    expect(find.text('你加入「登山社」了'), findsOneWidget);
    await signOut();
    await app.signIn();
    await ApiClient.instance.setActiveLedgerId('joined-inv2');
    await app.settle();
    expect(find.text('你加入「登山社」了'), findsNothing);

    // 還在路上的清單，登出以後才回來也不算。
    final slow = Completer<void>();
    server.invites = [inviteRow(id: 'inv3', ledger: '旅行')];
    ApiClient.testClientFactory = () => MockClient((request) async {
      final reply = await server.handle(request);
      if (request.url.path == '/api/ledgers/invitations') await slow.future;
      return reply;
    });
    unawaited(LedgerInvites.instance.refresh(force: true));
    await app.settle();
    await signOut();
    server.invites = [];
    ApiClient.testClientFactory = () => MockClient(server.handle);
    await app.signIn();
    slow.complete();
    await app.settle();
    expect(card, findsNothing);
    expect(LedgerInvites.instance.count, 0);

    // 首頁的引導卡：上一個人還沒記第一筆，下一個人已經記過，不能演成他剛記好。
    server.home = emptyHome();
    await signOut();
    await app.signIn();
    await app.written();
    expect(find.byType(HomeStartCard), findsOneWidget);
    server.home = startedHome();
    await signOut();
    await app.signIn();
    await app.written();
    expect(
      tester.widget<GuideCardArt>(find.byType(GuideCardArt)).still,
      isTrue,
    );
  });
}
