// 換頁的動作：返回手勢只關掉看得到的那一頁、減少動態時不會卡住、Android 不閃白。
import 'dart:io';

import 'package:assetpilot/screens/accounts_screen.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/nav_bar.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../link_fixture.dart';

/// 假裝 Android 16 送來返回手勢。
Future<void> swipeBack(WidgetTester tester) async {
  for (final (method, progress) in const [
    ('startBackGesture', 0.0),
    ('updateBackGestureProgress', .5),
    ('commitBackGesture', null),
  ]) {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.backGesture.name,
      SystemChannels.backGesture.codec.encodeMethodCall(
        MethodCall(
          method,
          progress == null
              ? null
              : {
                  'touchOffset': [5.0, 300.0],
                  'progress': progress,
                  'swipeEdge': 0,
                },
        ),
      ),
      (_) {},
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  testWidgets('Android 返回手勢一次只關掉最上面那一頁', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final app = LinkedApp(tester);
    await app.open();
    final section = tester
        .stateList<NavigatorState>(find.byType(Navigator))
        .elementAt(1);
    section.push<void>(ApPageRoute(builder: (_) => const AccountsScreen()));
    await app.settle();

    // 分頁裡的頁面上面蓋著記一筆：先關記一筆，帳戶那一頁留著。
    await tester.tap(find.byType(ApAddButton));
    await app.settle();
    await swipeBack(tester);
    await app.settle();
    expect(app.count(TransactionFormScreen), 0);
    expect(section.canPop(), isTrue);

    // 上面蓋著面板也一樣。
    apPickDate(section.context, initial: DateTime(2026, 12, 24));
    await app.settle();
    expect(find.byType(ApSheet), findsOneWidget);
    await swipeBack(tester);
    await app.settle();
    expect(find.byType(ApSheet), findsNothing);
    expect(section.canPop(), isTrue);

    // 沒有東西蓋著，才輪到帳戶那一頁。
    await swipeBack(tester);
    await app.settle();
    expect(section.canPop(), isFalse);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('iPhone 減少動態效果時，返回馬上看到上一頁', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light)
            .copyWith(platform: TargetPlatform.iOS),
        navigatorKey: navigator,
        // iPhone 只有 reduceMotion，app.dart 把它併進 MediaQuery。
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: const Text('上一頁'),
      ),
    );
    for (final form in [false, true]) {
      navigator.currentState!.push<void>(
        ApPageRoute(fullscreenDialog: form, builder: (_) => const Text('明細')),
      );
      await tester.pumpAndSettle();
      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump();
      expect(find.text('明細'), findsNothing);
    }
  });

  test('Android 換頁時露出來的底色和頁面相同', () {
    for (final look in Brightness.values) {
      final theme = buildAssetPilotTheme(look);
      final android =
          theme.pageTransitionsTheme.builders[TargetPlatform.android];
      expect(
        (android! as PredictiveBackPageTransitionsBuilder).fallbackColor,
        theme.scaffoldBackgroundColor,
      );
    }
  });

  test('頁面與面板只從共用的地方打開，要填的表單都從底下升起', () {
    final outside = <String>[];
    var forms = 0;
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart') || file.path.contains('generated')) {
        continue;
      }
      final code = file.readAsStringSync();
      if (!file.path.endsWith('ui/page_transitions.dart') &&
          code.contains('MaterialPageRoute(')) {
        outside.add('${file.path}: MaterialPageRoute');
      }
      if (code.contains('showModalBottomSheet')) {
        outside.add('${file.path}: showModalBottomSheet');
      }
      if (RegExp(r'\bshow(?:Adaptive)?Dialog\b[<(]').hasMatch(code)) {
        outside.add('${file.path}: 對話框要用 apShowDialog');
      }
      // 左上角是 ✕ 的都算：記一筆、帳戶、分類、權杖、首頁的編輯…
      for (final open in RegExp(
        r'ApPageRoute(?:<\w+>)?\(((?:(?!ApPageRoute)[\s\S]){0,200}?)\b([A-Z]\w*(?:Form|FormScreen|Editor|EditScreen))\(',
      ).allMatches(code)) {
        forms++;
        if (!open[1]!.contains('fullscreenDialog: true')) {
          outside.add('${file.path}: ${open[2]}');
        }
      }
    }
    expect(outside, isEmpty);
    expect(forms, greaterThan(18));
  });
}
