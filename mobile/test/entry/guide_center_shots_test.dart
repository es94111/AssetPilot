// 使用教學的目錄與課文。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'package:assetpilot/generated/guide_lessons.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/entry/guide_center.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/shots.dart';

void main() {
  testWidgets('完整目錄與課程在窄螢幕、深色和兩倍字級不溢出', (tester) async {
    SharedPreferences.setMockInitialValues({});
    for (final (device, look, scale) in [
      (Device.iphone, Brightness.light, 1.0),
      (Device.android, Brightness.dark, 1.0),
      (Device.narrow, Brightness.light, 2.0),
    ]) {
      Widget guide() =>
          GuideCenter(key: UniqueKey(), userId: 'preview-user', isAdmin: false);
      await shoot(
        tester,
        'catalog-${device.name}',
        device,
        guide(),
        brightness: look,
        textScale: scale,
        act: () async {
          await tester.pumpAndSettle();
          expect(find.text(trKey('uiGuideTopics')), findsOneWidget);
        },
      );
      await shoot(
        tester,
        'lesson-${device.name}',
        device,
        guide(),
        brightness: look,
        textScale: scale,
        act: () async {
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
