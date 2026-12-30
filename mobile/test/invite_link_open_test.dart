// App 開著時點了邀請的連結：直接看到邀請，按過「晚點再說」之後再點一次也要看得到。
import 'package:assetpilot/screens/ledger_screen.dart';
import 'package:assetpilot/screens/settings/invite_card.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'invites/invite_answers.dart';
import 'link_fixture.dart';

void main() {
  testWidgets('點信裡的連結就看到邀請，點擁有者傳的就看到帳本與成員', (tester) async {
    final app = LinkedApp(tester);
    app.server.links[mailToken] = linkOf(inviteRow());
    await app.open(login: true);
    const page = 'https://asset.shao.one/settings/ledgers';
    final mail = '$page?invite=$mailToken';
    const shared = '$page?invited=1&openExternalBrowser=1';
    await app.link(mail);
    expect(find.byType(InviteCard), findsOneWidget);

    // 還沒決定時再點一次，留在同一張。
    await app.later();
    await app.link(mail);
    expect(app.count(LedgerScreen), 1);
    expect(find.byType(InviteCard), findsOneWidget);

    await tester.tap(find.text('晚點再說'));
    await app.settle();
    expect(find.byType(InviteCard), findsNothing);
    await app.later();
    await app.link(mail);
    expect(find.byType(InviteCard), findsOneWidget);
    await app.back();
    await app.back();
    expect(app.navigator.canPop(), isFalse);

    // 擁有者自己傳的沒有權杖。記到一半的帳還在下面，同一個連結不越疊越多。
    await app.link('assetpilot://transaction/new?type=expense&amount=120');
    final form = tester.state(find.byType(TransactionFormScreen));
    await app.link(shared);
    expect(
      tester.widget<LedgerScreen>(find.byType(LedgerScreen)).invited,
      isTrue,
    );
    expect(find.byType(InviteCard), findsNothing);
    await app.later();
    await app.link(shared);
    expect(app.count(LedgerScreen), 1);
    await app.back();
    expect(tester.state(find.byType(TransactionFormScreen)), same(form));
    await app.back();

    // 別的網站、沒有邀請的一般網址都沒有反應。
    for (final link in [
      'https://evil.example/settings/ledgers?invited=1',
      page,
    ]) {
      await app.link(link);
      expect(app.navigator.canPop(), isFalse, reason: link);
    }
  });
}
