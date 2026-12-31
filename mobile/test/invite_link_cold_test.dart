// App 沒有開著，被邀請信的連結打開。Android 會一直記得這個連結，登出再登入不能重開一次。
import 'package:assetpilot/screens/settings/invite_card.dart';
import 'package:flutter_test/flutter_test.dart';

import 'invites/invite_answers.dart';
import 'link_fixture.dart';

void main() {
  testWidgets('被信裡的連結打開就看到邀請，只有一次', (tester) async {
    final app = LinkedApp(tester);
    app.server.links[mailToken] = linkOf(inviteRow());
    await app.open(
      initial: 'https://asset.shao.one/settings/ledgers?invite=$mailToken',
      login: true,
    );
    expect(find.byType(InviteCard), findsOneWidget);
    expect(find.text('小華 邀請你一起記「我們家」'), findsOneWidget);
    await app.back();
    await app.later();
    await app.show();
    expect(app.count(InviteCard), 0);
  });
}
