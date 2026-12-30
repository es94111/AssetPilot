// 系統啟動畫面的底色要和接著出現的天空相同，才不會先閃一下白。
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

String hex(Color color) => (color.toARGB32() & 0xFFFFFF)
    .toRadixString(16)
    .padLeft(6, '0')
    .toUpperCase();

void main() {
  /// 淺色主題剛打開的天空依時間不同，用白天的；深色一律是夜空。
  final sky = {
    Brightness.light: ApSky.day.colors.map(hex).toList(),
    Brightness.dark: ApSky.night.colors.map(hex).toList(),
  };

  test('Android', () {
    for (final (look, folder) in [
      (Brightness.light, 'values'),
      (Brightness.dark, 'values-night'),
    ]) {
      final colors = File(
        'android/app/src/main/res/$folder/colors.xml',
      ).readAsStringSync();
      String color(String name) =>
          RegExp('"$name">#([0-9A-F]{6})<').firstMatch(colors)![1]!;
      expect(sky[look], contains(color('launch_sky')));
      expect(
        color('page'),
        hex(buildAssetPilotTheme(look).scaffoldBackgroundColor),
      );
    }
  });

  test('iPhone', () {
    final set = jsonDecode(
      File(
        'ios/Runner/Assets.xcassets/LaunchSky.colorset/Contents.json',
      ).readAsStringSync(),
    ) as Map<String, dynamic>;
    for (final item in set['colors'] as List) {
      final parts = (item['color'] as Map)['components'] as Map;
      final look = item['appearances'] == null
          ? Brightness.light
          : Brightness.dark;
      expect(
        sky[look],
        contains(
          [
            for (final name in ['red', 'green', 'blue'])
              '${parts[name]}'.substring(2),
          ].join(),
        ),
      );
    }
    expect(
      File(
        'ios/Runner/Base.lproj/LaunchScreen.storyboard',
      ).readAsStringSync(),
      contains('<color key="backgroundColor" name="LaunchSky"/>'),
    );
  });
}
