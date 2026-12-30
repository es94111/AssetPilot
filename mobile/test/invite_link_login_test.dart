// 還沒登入、登入了別的帳號、登入過期時點了邀請的連結：登入以後要接著看到邀請。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/ledger_screen.dart';
import 'package:assetpilot/screens/login_screen.dart';
import 'package:assetpilot/screens/settings/invite_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'invites/invite_answers.dart';
import 'link_fixture.dart';

void main() {
  testWidgets('登入以後接著看到邀請，處理完就不再出現', (tester) async {
    final app = LinkedApp(tester);
    const page = 'https://asset.shao.one/settings/ledgers';
    final links = app.server.links;
    await app.open();
    app.server.others['/api/auth/logout'] = (_) => {'ok': true};
    final invite = find.byType(InviteCard), login = find.byType(LoginScreen);
    final hint = find.text('登入後就能打開共用帳本的邀請');
    Future<void> signOut() async {
      await tester.runAsync(ApiClient.instance.logout);
      await app.written();
      expect(login, findsOneWidget);
    }

    // 還沒登入：說要用哪個信箱，登入以後接著看到。這次登入的不是收到信的帳號。
    links[mailToken] = maskedLink();
    await app.gate();
    expect(login, findsOneWidget);
    expect(hint, findsNothing);
    await app.link('$page?invite=$mailToken');
    expect(login, findsOneWidget);
    expect(hint, findsOneWidget);
    expect(find.text('請用 hu•••@example.com 登入，才能加入。'), findsOneWidget);
    await app.later();
    await app.signIn();
    expect(find.text('這封邀請是寄給別的信箱'), findsOneWidget);

    // 換一個帳號，不必回去找那封信。
    await tester.tap(find.text('換帳號登入'));
    await app.settle();
    await tester.tap(find.text('登出').last);
    await app.written();
    expect(login, findsOneWidget);
    expect(hint, findsOneWidget, reason: '登出時留下的那一份也要說');
    links[mailToken] = linkOf(inviteRow());
    await app.later();
    await app.signIn();
    expect(invite, findsOneWidget);

    // 加入以後登出再登入，不會再出現，也不會跟著下一個人。
    await tester.tap(find.text('加入帳本'));
    await app.settle();
    expect(ApiClient.instance.activeLedgerId, 'joined-inv1');
    expect(find.text('你加入「我們家」了'), findsOneWidget);
    expect(invite, findsNothing);
    await signOut();
    expect(hint, findsNothing);
    await app.signIn();
    expect(find.text('你加入「我們家」了'), findsNothing);
    expect(app.count(LedgerScreen), 0);
    await signOut();

    // 擁有者自己傳的網址，沒有權杖。還沒登入時收到，登入後一樣接著打開。
    await app.link('$page?invited=1&openExternalBrowser=1');
    await app.later();
    await app.signIn();
    expect(app.count(LedgerScreen), 1);
    expect(
      tester.widget<LedgerScreen>(find.byType(LedgerScreen)).invited,
      isTrue,
    );
    expect(invite, findsNothing);

    // 在那一頁換帳號，登入後還是同一頁。自己離開就算處理過了。
    await signOut();
    await app.signIn();
    expect(app.count(LedgerScreen), 1);
    await app.back();
    await signOut();
    await app.signIn();
    expect(app.count(LedgerScreen), 0);

    // 登入早就過期：邀請先出現，伺服器才說要重新登入。
    final online = Completer<void>();
    ApiClient.testClientFactory = () => MockClient((request) async {
      await online.future;
      return app.server.handle(request);
    });
    app.server.rejected['/api/ledgers'] = 401;
    links['b' * 64] = linkOf(inviteRow(id: 'inv2'));
    await app.link('$page?invite=${'b' * 64}');
    expect(find.byType(InviteReading), findsOneWidget);
    online.complete();
    await app.written();
    expect(login, findsOneWidget);
    app.server.rejected.clear();
    await app.later();
    await app.signIn();
    expect(invite, findsOneWidget);
  });
}
