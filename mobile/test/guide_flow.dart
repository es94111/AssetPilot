import 'dart:io';
import 'dart:ui' as ui;

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/entry/guide_center.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// 使用教學從頭走到尾：目錄、搜尋、課文、標為已學。
///
/// 模擬器的整合測試與一般測試環境跑同一段，課程的名稱改了，平常跑測試就會知道。
void guideFlow() {
  final previewKey = GlobalKey();
  final userId = 'guide-preview-${DateTime.now().microsecondsSinceEpoch}';

  setUp(() {
    ApiClient.testClientFactory = () => MockClient((request) async {
      fail('使用教學不需要讀寫帳本：${request.method} ${request.url.path}');
    });
  });
  tearDown(() => ApiClient.testClientFactory = null);

  Future<void> openGuide(WidgetTester tester, {bool reduced = false}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(
          reduced ? Brightness.dark : Brightness.light,
        ),
        builder: (context, child) => RepaintBoundary(
          key: previewKey,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: reduced,
              textScaler: TextScaler.linear(reduced ? 2 : 1),
            ),
            child: child!,
          ),
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => GuideCenter.show(context, userId: userId),
                child: const Text('打開使用教學'),
              ),
            ),
          ),
        ),
      ),
    );
    await tap(tester, '打開使用教學');
  }

  Future<void> capture(String name) async {
    if (!const bool.fromEnvironment('ASSETPILOT_GUIDE_SHOTS')) return;
    final boundary =
        previewKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final preview = await boundary.toImage(pixelRatio: 2);
    try {
      final png = (await preview.toByteData(format: ui.ImageByteFormat.png))!;
      final directory = await getApplicationSupportDirectory();
      await directory.create(recursive: true);
      await File('${directory.path}/guide-$name.png').writeAsBytes(
        png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
      );
    } finally {
      preview.dispose();
    }
  }

  for (final reduced in [false, true]) {
    testWidgets('找到一課，看完標為已學，再看下一課${reduced ? '（減少動態、兩倍字級）' : ''}', (
      tester,
    ) async {
      await openGuide(tester, reduced: reduced);
      expect(find.text('教學目錄'), findsOneWidget);
      if (!reduced) await capture('library');
      final search = find.byType(EditableText);
      await tester.enterText(search, '把以前的紀錄搬進來');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tap(tester, '把以前的紀錄搬進來');
      expect(find.text('在原本的 App 或試算表匯出 CSV'), findsOneWidget);
      // 減少動態時是三張圖，沒有播放鍵。
      expect(find.text('重播動畫'), reduced ? findsNothing : findsOneWidget);
      if (!reduced) await capture('import');
      await tap(tester, '標為已學');
      expect(find.text('已學完'), findsOneWidget);
      await tap(tester, '下一課');
      expect(find.text('把交易下載成試算表'), findsOneWidget);
      await tap(tester, '上一課');
      expect(find.text('把以前的紀錄搬進來'), findsOneWidget);
      await tap(tester, '取消已學');
      expect(find.text('標為已學'), findsOneWidget);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator
        ..pop()
        ..pop();
      await tester.pumpAndSettle();
      expect(find.text('打開使用教學'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

Future<void> tap(WidgetTester tester, String label) async {
  final control = find.byWidgetPredicate(
    (widget) => widget is Text && widget.data == label,
    description: '教學按鈕「$label」',
  );
  expect(control, findsOneWidget);
  await Scrollable.ensureVisible(tester.element(control), alignment: 0.5);
  await tester.pumpAndSettle();
  await tester.tap(control.hitTestable());
  await tester.pumpAndSettle();
}
