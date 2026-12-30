import 'dart:io';
import 'dart:ui' as ui;

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/onboarding_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart';
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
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
                onPressed: () => OnboardingScreen.show(context, userId: userId),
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

  testWidgets('關閉教學後可以重開，並走完入門三步', (tester) async {
    await openGuide(tester);
    await tap(tester, '跳過');
    expect(find.byType(OnboardingScreen), findsNothing);
    await tap(tester, '打開使用教學');
    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(find.text('記一筆'), findsOneWidget);
    expect(find.text('記下今天的午餐'), findsOneWidget);
    await tap(tester, '試記午餐');
    expect(find.bySemanticsLabel('已試記'), findsOneWidget);
    await tap(tester, '重播動畫');
    await tap(tester, '下一步');
    expect(find.text('這個月還能花多少？'), findsOneWidget);
    await tap(tester, '播放示範');
    expect(find.textContaining(r'NT$2,880'), findsOneWidget);
    await tap(tester, '上一步');
    expect(find.text('記下今天的午餐'), findsOneWidget);
    await tap(tester, '下一步');
    final pages = find.byType(PageView);
    await tester.drag(pages, Offset(-tester.getSize(pages).width * .8, 0));
    await tester.pumpAndSettle();
    expect(find.text('找回這筆午餐費'), findsOneWidget);
    await tap(tester, '先看看');
    expect(find.text('打開使用教學'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('減少動態與兩倍字級時，仍可完成教學', (tester) async {
    await openGuide(tester, reduced: true);
    expect(find.byType(OnboardingScreen), findsOneWidget);
    await tap(tester, '試記午餐');
    expect(find.text('已試記'), findsOneWidget);
    expect(find.text('重播動畫'), findsNothing);
    await tap(tester, '下一步');
    await tap(tester, '下一步');
    await tap(tester, '先看看');
    expect(find.text('打開使用教學'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('延伸教學可重開，回到入門時保留原進度', (tester) async {
    await openGuide(tester);
    await tap(tester, '下一步');
    await tap(tester, '更多教學');
    expect(find.text('教學目錄'), findsOneWidget);
    await capture('library');
    final search = find.byType(EditableText);
    await tester.enterText(search, '匯入與對帳');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tap(tester, '匯入與對帳');
    expect(find.text('操作步驟'), findsOneWidget);
    await capture('import');
    await tap(tester, '標為已學');
    expect(find.text('已學完'), findsOneWidget);
    await tap(tester, '下一課');
    expect(find.text('下載交易或準備搬遷'), findsOneWidget);
    await tap(tester, '上一課');
    expect(find.text('匯入與對帳'), findsOneWidget);
    await tap(tester, '取消已學');
    expect(find.text('標為已學'), findsOneWidget);
    await tap(tester, '回到入門教學');
    expect(find.text('這個月還能花多少？'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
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
