import 'dart:io';
import 'dart:ui' as ui;

import 'package:assetpilot/screens/entry/guide_player.dart';
import 'package:assetpilot/screens/entry/guide_stage.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart';

/// 使用者自己的內容，故意放很長。
const long = {
  'name': '跟同事去巷口熱炒吃晚餐',
  'amount': '−1,234,567',
  'was': '−1,234,567',
  'now': '98,765,432',
  'then': '2024 年 11 月 30 日',
};
const names = [
  'start',
  'recorded',
  'budget-1',
  'balance-2',
  'recurring-3',
  'done',
  'back',
];

void main() {
  testWidgets('引導卡填使用者自己的內容，太長會截斷，五秒內停下來', (tester) async {
    await tester.runAsync(loadAppFonts);
    final films = <String, GuideTimeline>{};
    await tester.runAsync(() async {
      for (final name in names) {
        films[name] = await GuideTimeline.load('card-$name');
      }
    });
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(393 * 2, 1300 * 2);
    addTearDown(tester.view.reset);
    final shot = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildAssetPilotTheme(Brightness.light),
          home: Scaffold(
            body: Column(
              children: [
                for (final name in names)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                    child: SizedBox(
                      width: 343,
                      child: GuideCardArt(
                        timeline: films[name]!,
                        values: long,
                        hour: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final folder = Platform.environment['AP_SHOTS'];
    if (folder == null) return;
    await tester.runAsync(() async {
      final image =
          await (shot.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$folder/cards-long.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  });
}
