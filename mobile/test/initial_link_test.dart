// 打開 App 的那個連結只處理一次。Android 會一直記得它，登出再登入不能重開一次。
import 'package:assetpilot/screens/accounts_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'link_fixture.dart';

void main() {
  testWidgets('登出再登入，不會再打開之前那則通知', (tester) async {
    final app = LinkedApp(tester);
    await app.open(initial: 'assetpilot://notification/accounts?tap=1');
    expect(find.byType(AccountsScreen), findsOneWidget);
    // 過了擋重複的那兩秒。
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2100)),
    );
    await app.show();
    expect(app.count(AccountsScreen), 0);
    expect(app.navigator.canPop(), isFalse);
    // 新的通知照樣打得開。
    await app.tap('accounts');
    expect(find.byType(AccountsScreen), findsOneWidget);
  });
}
