// 「更多」的圖。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart';
import 'login_shots_test.dart' show large, sideways, wide;
import 'more_fixture.dart';

void main() {
  const looks = [
    (Device.iphone, Brightness.light, 1.0),
    (Device.iphone, Brightness.dark, 1.0),
    (Device.android, Brightness.light, 1.0),
    (Device.narrow, Brightness.light, 1.0),
    (large, Brightness.light, 1.0),
    (Device.se, Brightness.light, 2.0),
    (Device.tablet, Brightness.light, 1.0),
    (wide, Brightness.dark, 1.0),
    (sideways, Brightness.light, 1.0),
  ];

  Future<void> draw(
    WidgetTester tester,
    String name,
    Iterable<(Device, Brightness, double)> looks, {
    Future<void> Function()? act,
  }) async {
    for (final (device, look, scale) in looks) {
      await shoot(
        tester,
        name,
        device,
        KeyedSubtree(key: UniqueKey(), child: morePage()),
        brightness: look,
        textScale: scale,
        act: () async {
          await tester.pumpAndSettle();
          await act?.call();
        },
      );
    }
  }

  testWidgets('更多', (tester) async {
    await signIn(tester);
    await draw(tester, 'more', looks);
    await draw(
      tester,
      'more-end',
      looks,
      act: () async {
        await tester.scrollUntilVisible(
          find.text('登出'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.drag(
          find.byType(Scrollable).first,
          const Offset(0, -600),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
      },
    );
    await draw(
      tester,
      'more-search',
      looks.take(1),
      act: () async {
        await tester.enterText(find.byType(TextField), '股');
        await tester.pumpAndSettle();
      },
    );
  });

  testWidgets('檢視者', (tester) async {
    await signIn(tester, ledgerId: 'home', readOnly: true);
    await draw(tester, 'more-viewer', looks.take(1));
  });
}
