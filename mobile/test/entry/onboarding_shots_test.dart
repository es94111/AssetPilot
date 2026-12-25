// 使用教學的各種樣子。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'package:assetpilot/screens/onboarding_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart';
import 'login_shots_test.dart' show sideways, wide;

void main() {
  testWidgets('三張說明', (tester) async {
    for (final (device, look, scale) in [
      (Device.iphone, Brightness.light, 1.0),
      (Device.android, Brightness.dark, 1.0),
      (Device.narrow, Brightness.light, 2.0),
      (Device.se, Brightness.light, 1.0),
      (Device.tablet, Brightness.light, 1.0),
      (wide, Brightness.dark, 1.0),
      (sideways, Brightness.light, 1.0),
    ]) {
      for (var page = 0; page < 3; page++) {
        await shoot(
          tester,
          'start-${page + 1}',
          device,
          OnboardingScreen(key: UniqueKey(), first: true),
          brightness: look,
          textScale: scale,
          act: () async {
            for (var i = 0; i < page; i++) {
              await tester.tap(find.text('下一步'));
              await tester.pumpAndSettle();
            }
          },
        );
      }
    }
  });
}
