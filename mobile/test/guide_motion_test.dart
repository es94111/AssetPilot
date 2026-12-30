import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('切換分頁保留各自導覽，減少動態時直接顯示', (
    tester,
  ) async {
    final selected = ValueNotifier('home');
    final keys = {
      for (final id in apSectionIds) id: GlobalKey<NavigatorState>(),
    };
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: ValueListenableBuilder(
          valueListenable: selected,
          builder: (_, value, _) => ApShell(
            selected: value,
            pinned: const ['transactions', 'stocks'],
            navigators: keys,
            pageBuilder: (id) => Scaffold(body: Text(id)),
            onSelected: (id) => selected.value = id,
            onAdd: (_) {},
          ),
        ),
      ),
    );
    final homeNavigator = keys['home']!.currentState;
    selected.value = 'transactions';
    await tester.pump();
    final apShell = find.byType(ApShell);
    final fade = find
        .descendant(of: apShell, matching: find.byType(FadeTransition))
        .first;
    expect(
      tester.widget<FadeTransition>(fade).opacity.value,
      inExclusiveRange(0.0, 1.0),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
    expect(keys['home']!.currentState, same(homeNavigator));
    expect(find.text('home'), findsNothing);
    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
      tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    await tester.pump();
    selected.value = 'home';
    await tester.pump();
    expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
    expect(find.text('home'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    selected.dispose();
  });

  testWidgets('減少動態時仍可使用 iOS 邊緣返回', (tester) async {
    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
      tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light)
            .copyWith(platform: TargetPlatform.iOS),
        navigatorKey: navigator,
        home: const Scaffold(body: Text('Root')),
      ),
    );
    navigator.currentState!.push<void>(
      MaterialPageRoute(builder: (_) => const Scaffold(body: Text('Details'))),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getTopLeft(find.text('Details')).dx, 0);
    await tester.pumpAndSettle();
    await tester.flingFrom(const Offset(5, 300), const Offset(600, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('Root'), findsOneWidget);
  });
}
