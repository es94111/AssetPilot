// 和 `integration_test/accounting_ux_test.dart` 同一段流程，不需要裝置，每次都會跑到。
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_flow.dart';
import 'plugin_mocks.dart';

void main() {
  // 模擬器上是 iPhone 的外觀，按鈕和 Android 不完全一樣，兩種都要走得完。
  const both = TargetPlatformVariant({
    TargetPlatform.android,
    TargetPlatform.iOS,
  });
  testWidgets('手機導覽、記一筆、下鑽、報表與換帳本', variant: both, (tester) async {
    tester.view
      ..physicalSize = const Size(1179, 2556)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    mockPlugins(tester);
    await runAppFlow(tester);
  });
}
