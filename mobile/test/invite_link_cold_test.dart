// App 沒有開著，被邀請信的連結打開。Android 會一直記得這個連結，登出再登入不能重開一次。
import 'package:assetpilot/screens/settings/invite_card.dart';
import 'package:flutter_test/flutter_test.dart';

import 'link_fixture.dart';

void main() {
  testWidgets('被信裡的連結打開就看到邀請，只有一次', (tester) async {
    final app = LinkedApp(tester);
    await app.open(
      initial: 'https://asset.shao.one/settings/ledgers?invite=${'a' * 64}',
      login: true,
    );
    expect(find.byType(InviteCard), findsOneWidget);
    await app.back();
    await app.later();
    await app.show();
    expect(app.count(InviteCard), 0);
  });
}
