// 和 `integration_test/accounting_ux_test.dart` 同一段流程，不需要裝置，每次都會跑到。
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'app_flow.dart';
import 'plugin_mocks.dart';

void main() {
  testWidgets('手機導覽、記一筆、下鑽、報表與換帳本', (tester) async {
    tester.view
      ..physicalSize = const Size(1179, 2556)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    mockPlugins(tester);
    await runAppFlow(tester);
  });
}
