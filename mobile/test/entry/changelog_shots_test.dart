// 版本資訊的圖。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'package:assetpilot/screens/changelog_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart';
import '../ui/tx_fixture.dart' show Json;
import 'changelog_test.dart' show installed, realNotes, release;
import 'login_shots_test.dart' show large, sideways, wide;
import 'more_fixture.dart';

void main() {
  Future<void> draw(
    WidgetTester tester,
    String name,
    List<(Device, Brightness, double)> looks,
  ) async {
    for (final (device, look, scale) in looks) {
      await shoot(
        tester,
        name,
        device,
        KeyedSubtree(key: UniqueKey(), child: const ChangelogScreen()),
        brightness: look,
        textScale: scale,
        act: () => waitForRetries(tester),
      );
    }
  }

  final Json next = release(
    '7.1.0',
    changes: [
      {'tag': 'new', 'text': '更多頁可以直接切換帳本、隱藏金額和登出。'},
      {'tag': 'fixed', 'text': '離線草稿沒有送成功時，會說明原因，改好就能再送。'},
    ],
  )..['title'] = '重新整理入口與草稿';

  testWidgets('已是最新版', (tester) async {
    installed('7.0.1');
    await signIn(tester, changelog: realNotes());
    await draw(tester, 'news', const [
      (Device.iphone, Brightness.light, 1),
      (Device.android, Brightness.dark, 1),
      (Device.tablet, Brightness.light, 1),
    ]);
  });

  testWidgets('有新版', (tester) async {
    installed('7.0.1');
    await signIn(tester, changelog: realNotes(newer: [next]));
    await draw(tester, 'news-update', const [
      (Device.iphone, Brightness.light, 1),
      (Device.iphone, Brightness.dark, 1),
      (Device.android, Brightness.light, 1),
      (Device.narrow, Brightness.light, 1),
      (large, Brightness.light, 1),
      (Device.se, Brightness.light, 2),
      (wide, Brightness.dark, 1),
      (sideways, Brightness.light, 1),
    ]);
  });

  testWidgets('沒有網路', (tester) async {
    installed('7.0.1');
    await signIn(tester, online: false);
    await draw(tester, 'news-offline', const [
      (Device.iphone, Brightness.light, 1),
    ]);
  });
}
