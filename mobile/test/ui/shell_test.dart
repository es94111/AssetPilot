// 導覽外框：分頁、返回手勢、點狀態列、＋。
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/nav_bar.dart';
import 'package:assetpilot/ui/platform.dart';
import 'package:assetpilot/ui/scaffold.dart';
import 'package:assetpilot/ui/shell.dart';

class _Host extends StatefulWidget {
  const _Host({this.old = false});

  /// 用沒改版的頁面（一般的 Scaffold）。
  final bool old;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  final navigators = {
    for (final id in apSectionIds) id: GlobalKey<NavigatorState>(),
  };
  String selected = 'home';
  final added = <ApAddType?>[];

  Widget page(String id) {
    final list = Builder(
      builder: (context) => ListView(
        padding: EdgeInsets.only(bottom: ApScaffold.bottomPadding(context)),
        children: [
          TextButton(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    ApScaffold(title: '$id 詳細', body: const Text('內容')),
              ),
            ),
            child: Text('打開 $id'),
          ),
          const TextField(),
          for (var i = 0; i < 40; i++)
            SizedBox(height: 48, child: Text('$id-$i')),
        ],
      ),
    );
    return widget.old
        ? Scaffold(body: list)
        : ApScaffold(title: '標題 $id', body: list);
  }

  @override
  Widget build(BuildContext context) => ApShell(
    selected: selected,
    pinned: const ['transactions', 'stocks'],
    navigators: navigators,
    pageBuilder: page,
    onSelected: (id) => setState(() => selected = id),
    onAdd: added.add,
  );
}

Future<_HostState> _pump(
  WidgetTester tester, {
  Size size = const Size(393, 852),
  double top = 59,
  double bottom = 34,
  bool old = false,
  bool highContrast = false,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size
    ..padding = FakeViewPadding(top: top, bottom: bottom)
    ..viewPadding = FakeViewPadding(top: top, bottom: bottom);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(highContrast: highContrast);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAssetPilotTheme(Brightness.light),
      home: _Host(old: old),
    ),
  );
  await tester.pumpAndSettle();
  return tester.state(find.byType(_Host));
}

final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);
final _phones = TargetPlatformVariant({
  TargetPlatform.iOS,
  TargetPlatform.android,
});
final _android = TargetPlatformVariant.only(TargetPlatform.android);

Future<void> _tapStatusBar(WidgetTester tester) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    SystemChannels.statusBar.name,
    SystemChannels.statusBar.codec.encodeMethodCall(
      const MethodCall('handleScrollToTop'),
    ),
    (_) {},
  );
  await tester.pumpAndSettle();
}

void main() {
  final nav = find.byType(ApNavBar);
  Finder tab(String key) =>
      find.descendant(of: nav, matching: find.text(trKey(key)));

  testWidgets('手機五格可以切換，每一格記得自己的位置', (tester) async {
    final host = await _pump(tester);
    for (final key in [
      'mobileLegacyHome',
      'mobileLegacyTransactions',
      'uiAppInvest',
      'mobileLegacyMore',
    ]) {
      expect(tab(key), findsOneWidget);
    }
    await tester.tap(tab('uiAppInvest'));
    await tester.pumpAndSettle();
    expect(host.selected, 'stocks');
    await tester.tap(find.text('打開 stocks'));
    await tester.pumpAndSettle();
    await tester.tap(tab('mobileLegacyHome'));
    await tester.pumpAndSettle();
    expect(find.text('標題 home'), findsOneWidget);
    await tester.tap(tab('uiAppInvest'));
    await tester.pumpAndSettle();
    expect(find.text('stocks 詳細'), findsOneWidget);
    // 再點一次目前的分頁，回到這一格的第一頁。
    await tester.tap(tab('uiAppInvest'));
    await tester.pumpAndSettle();
    expect(find.text('stocks 詳細'), findsNothing);
  }, variant: _phones);

  testWidgets('沒打開過的分頁不會先建立', (tester) async {
    await _pump(tester, size: const Size(834, 1112));
    expect(find.text('標題 accounts', skipOffstage: false), findsNothing);
    await tester.tap(find.text(trKey('featuresCommonAccount')));
    await tester.pumpAndSettle();
    expect(find.text('標題 accounts'), findsOneWidget);
  });

  testWidgets('手機橫放仍用底部導覽，平板用 80 寬側欄', (tester) async {
    await _pump(tester, size: const Size(852, 393));
    expect(nav, findsOneWidget);
    await _pump(tester, size: const Size(834, 1112));
    expect(nav, findsNothing);
    expect(tester.getSize(find.byType(ApNavRail)).width, closeTo(80, 1));
  }, variant: _phones);

  testWidgets('＋短按記一筆，長按選類型', (tester) async {
    final host = await _pump(tester);
    final add = find.byType(ApAddButton);
    await tester.tap(add);
    expect(host.added, [null]);
    for (final (type, key) in [
      (ApAddType.expense, 'featuresCommonExpense'),
      (ApAddType.income, 'featuresCommonIncome'),
      (ApAddType.transfer, 'featuresTransactionsTransfer'),
    ]) {
      await tester.longPress(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text(trKey(key)));
      await tester.pumpAndSettle();
      expect(host.added.last, type);
    }
    final node = tester
        .getSemantics(
          find.bySemanticsLabel(trKey('mobileLegacyAddTransaction')),
        )
        .getSemanticsData();
    expect(node.customSemanticsActionIds, hasLength(3));
  }, variant: _phones);

  testWidgets('iPhone 從左緣滑可以返回', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('打開 home'));
    await tester.pumpAndSettle();
    expect(find.text('home 詳細'), findsOneWidget);
    await tester.flingFrom(const Offset(3, 400), const Offset(320, 0), 900);
    await tester.pumpAndSettle();
    expect(find.text('home 詳細'), findsNothing);
  }, variant: _ios);

  testWidgets('Android 返回先關子頁，在第一頁才離開 App', (tester) async {
    await _pump(tester, bottom: 24);
    final exits = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.pop') exits.add(call.method);
        return null;
      },
    );
    await tester.tap(find.text('打開 home'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('home 詳細'), findsNothing);
    expect(exits, isEmpty);
    await tester.binding.handlePopRoute();
    expect(exits, hasLength(1));
  }, variant: _android);

  for (final (name, size, old) in [
    ('手機', const Size(393, 852), false),
    ('手機的舊頁面', const Size(393, 852), true),
    ('平板', const Size(834, 1112), false),
  ]) {
    testWidgets('$name點狀態列回到頂端', (tester) async {
      await _pump(tester, size: size, old: old);
      await tester.drag(find.text('home-3'), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(find.text('打開 home').hitTestable(), findsNothing);
      await _tapStatusBar(tester);
      expect(find.text('打開 home').hitTestable(), findsOneWidget);
    }, variant: _ios);
  }

  testWidgets('新頁面延伸到膠囊下面，最後一列仍捲得出來；舊頁面停在膠囊上面', (tester) async {
    for (final old in [false, true]) {
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, old: old);
      final list = tester.getRect(find.byType(ListView).first);
      final top = tester.getRect(nav).top;
      expect(list.bottom, old ? closeTo(top, .5) : 852);
      await tester.drag(find.byType(ListView).first, const Offset(0, -5000));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('home-39')).bottom, lessThan(top));
    }
  }, variant: _ios);

  testWidgets('鍵盤打開時，頁面剛好停在鍵盤上緣', (tester) async {
    for (final old in [false, true]) {
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, old: old);
      tester.view
        ..viewInsets = const FakeViewPadding(bottom: 336)
        ..padding = const FakeViewPadding(top: 59);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(ListView).first).bottom, 852 - 336);
    }
  }, variant: _phones);

  testWidgets('鍵盤打開和收起時不重建頁面，正在打的字和焦點都還在', (tester) async {
    for (final old in [false, true]) {
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, old: old);
      final field = find.byType(EditableText).first;
      await tester.tap(field);
      await tester.enterText(field, '早餐');
      final state = tester.state<EditableTextState>(field);
      for (final (keyboard, safe) in const [(336.0, 0.0), (0.0, 34.0)]) {
        tester.view
          ..viewInsets = FakeViewPadding(bottom: keyboard)
          ..padding = FakeViewPadding(top: 59, bottom: safe);
        await tester.pumpAndSettle();
        expect(tester.state<EditableTextState>(field), same(state));
        expect(state.widget.focusNode.hasFocus, isTrue);
        expect(find.text('早餐'), findsOneWidget);
      }
    }
  }, variant: _phones);

  testWidgets('只有 iPhone 有一層模糊，提高對比時沒有', (tester) async {
    final blur = find.byWidgetPredicate(
      (w) =>
          w is BackdropFilter &&
          w.filter == ImageFilter.blur(sigmaX: 10, sigmaY: 10),
    );
    final apple = defaultTargetPlatform == TargetPlatform.iOS;
    await _pump(tester);
    expect(find.byType(BackdropFilter), apple ? findsOneWidget : findsNothing);
    expect(blur, apple ? findsOneWidget : findsNothing);
    await _pump(tester, highContrast: true);
    expect(find.byType(BackdropFilter), findsNothing);
  }, variant: _phones);

  testWidgets('iPhone 開「減少透明度」時不透明', (tester) async {
    const channel = MethodChannel('assetpilot/accessibility');
    var reduce = true;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'reduceTransparency' ? reduce : null,
    );
    await _pump(tester);
    await ApTransparency.refresh();
    await tester.pump();
    expect(find.byType(BackdropFilter), findsNothing);
    reduce = false;
    await ApTransparency.refresh();
    await tester.pump();
    expect(find.byType(BackdropFilter), findsOneWidget);
  }, variant: _ios);
}
