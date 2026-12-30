// 哪些動作會震、兩個平台各用哪一種。長按由 InkWell 負責，不能震兩次。
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/charts/charts.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final felt = <String>[];

  void listen(WidgetTester t) {
    felt.clear();
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        felt.add('${call.arguments ?? 'longPress'}'.split('.').last);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
  }

  Widget app(Widget child) => MaterialApp(
    theme: buildAssetPilotTheme(Brightness.light)
        .copyWith(platform: defaultTargetPlatform),
    home: Scaffold(body: Center(child: child)),
  );

  const both = TargetPlatformVariant({
    TargetPlatform.iOS,
    TargetPlatform.android,
  });
  bool ios() => defaultTargetPlatform == TargetPlatform.iOS;

  testWidgets('存好、沒存成、切換、開關、刪除', (t) async {
    listen(t);
    for (final kind in ApHaptic.values) {
      await apHaptic(kind);
    }
    expect(felt, [
      'successNotification',
      'errorNotification',
      'selectionClick',
      if (ios()) 'lightImpact',
      ios() ? 'warningNotification' : 'successNotification',
    ]);
  }, variant: both);

  testWidgets('長按一列只震一次', (t) async {
    listen(t);
    await t.pumpWidget(
      app(ApRow(title: '午餐', onTap: () {}, onLongPress: () {})),
    );
    await t.longPress(find.text('午餐'));
    expect(felt, [ios() ? 'heavyImpact' : 'longPress']);
  }, variant: both);

  testWidgets('按整列和按開關，都只震一次', (t) async {
    listen(t);
    await t.pumpWidget(
      app(ApSwitchRow(title: '提醒', value: false, onChanged: (_) {})),
    );
    await t.tap(find.text('提醒'));
    await t.tap(find.byType(Switch));
    expect(felt, ios() ? ['lightImpact', 'lightImpact'] : isEmpty);
  }, variant: both);

  testWidgets('一年的圖快速拖曳，震動隔 80 毫秒以上', (t) async {
    listen(t);
    await t.pumpWidget(
      app(
        ApLine(
          dates: [
            for (var i = 0; i < 365; i++) DateTime(2026).add(Duration(days: i)),
          ],
          series: [
            ApLineSeries(
              name: '總資產',
              values: [for (var i = 0; i < 365; i++) i],
            ),
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    final center = t.getCenter(find.byType(ApLine));
    final finger = await t.startGesture(center + const Offset(0, 20));
    for (var i = 1; i <= 30; i++) {
      await finger.moveBy(
        const Offset(8, 0),
        timeStamp: Duration(milliseconds: 16 * i),
      );
    }
    await finger.up();
    expect(felt.length, inInclusiveRange(4, 7), reason: '480 毫秒');
    await t.pump(const Duration(seconds: 3));
  }, variant: both);
}
