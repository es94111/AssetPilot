// 管理員從首頁打開使用教學，要有管理後台的課。
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/entry/guide_center.dart';
import 'package:flutter_test/flutter_test.dart';

import '../link_fixture.dart';
import 'start_answers.dart';

void main() {
  testWidgets('從引導卡打開教學，管理員多了後台的課', (tester) async {
    final app = LinkedApp(tester);
    app.server.home = emptyHome();
    await app.open(login: true);
    Future<bool> asAdmin(bool admin) async {
      app.server.others['/api/auth/me'] = (_) => {
        'user': {'id': 'evan', 'isAdmin': admin},
      };
      await app.show();
      await app.written();
      await tester.tap(find.text(trKey('uiGuideTitle')).hitTestable());
      await app.written();
      return tester.widget<GuideCenter>(find.byType(GuideCenter)).isAdmin;
    }

    expect(await asAdmin(false), isFalse);
    expect(await asAdmin(true), isTrue);
  });
}
