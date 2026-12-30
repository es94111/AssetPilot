// 使用教學的各種樣子。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'package:assetpilot/generated/guide_lessons.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/onboarding_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  testWidgets('試記午餐後的交易列', (tester) async {
    await shoot(
      tester,
      'start-practiced',
      Device.iphone,
      const OnboardingScreen(first: true),
      act: () async {
        await tester.tap(find.text(trKey('uiGuidePractice')));
        await tester.pumpAndSettle();
        expect(find.text(trKey('uiGuideReplay')), findsOneWidget);
      },
    );
  });

  testWidgets('完整目錄與課程在窄螢幕、深色和兩倍字級不溢出', (tester) async {
    SharedPreferences.setMockInitialValues({});
    for (final (device, look, scale) in [
      (Device.iphone, Brightness.light, 1.0),
      (Device.android, Brightness.dark, 1.0),
      (Device.narrow, Brightness.light, 2.0),
    ]) {
      final name = 'catalog-${device.name}';
      await shoot(
        tester,
        name,
        device,
        const OnboardingScreen(userId: 'preview-user'),
        brightness: look,
        textScale: scale,
        act: () async {
          await tester.tap(find.text(trKey('uiGuideMore')));
          await tester.pumpAndSettle();
          expect(find.text(trKey('uiGuideTopics')), findsOneWidget);
        },
      );
      await shoot(
        tester,
        'lesson-${device.name}',
        device,
        const OnboardingScreen(userId: 'preview-user'),
        brightness: look,
        textScale: scale,
        act: () async {
          await tester.tap(find.text(trKey('uiGuideMore')));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField), '匯入');
          await tester.pumpAndSettle();
          final lesson = find.text(
            guideLessons.firstWhere((lesson) => lesson.id == 'import').title,
          );
          await tester.ensureVisible(lesson);
          await tester.pumpAndSettle();
          await tester.tap(lesson);
          await tester.pumpAndSettle();
          expect(find.text(trKey('uiGuideResult')), findsOneWidget);
        },
      );
    }
  });
}
