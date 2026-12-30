import 'dart:io';
import 'dart:ui' as ui;

import 'package:assetpilot/generated/guide_lessons.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/entry/guide_player.dart';
import 'package:assetpilot/screens/entry/guide_stage.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart';

const steps = [
  '用收到邀請的那個信箱登入',
  '看清楚是哪本帳、你能做什麼，再按「加入帳本」',
  '要記自己的帳，按左上角的帳本名稱換回「個人帳本」',
];

void main() {
  late GuideTimeline join;
  final shot = GlobalKey();
  Future<void> open(WidgetTester tester, {bool auto = true, double tail = 0, double scale = 1, Brightness look = Brightness.light}) async {
    await tester.runAsync(loadAppFonts);
    await tester.runAsync(() async => join = await GuideTimeline.load('join'));
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(393, 852) * 2;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildAssetPilotTheme(look),
          builder: (_, child) => ApMotionScope(child: child!),
          home: Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                GuidePlayer(timeline: join, steps: steps, auto: auto, hour: 12),
                SizedBox(height: tail),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> save(WidgetTester tester, String name) async {
    final folder = Platform.environment['AP_SHOTS'];
    if (folder == null) return;
    await tester.runAsync(() async {
      final image = await (shot.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$folder/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  GuidePlayerState player(WidgetTester tester) => tester.state(find.byType(GuidePlayer, skipOffstage: false));

  testWidgets('自動播一次、可以暫停、跳步、重播', (tester) async {
    await open(tester);
    await tester.pump(const Duration(milliseconds: 900));
    expect(player(tester).time, closeTo(900, 20));
    await tester.tap(find.text(trKey('uiGuidePause')));
    await tester.pumpAndSettle(); // 還在要求畫面更新的話，這裡會逾時
    expect(player(tester).time, closeTo(900, 20));
    await tester.tap(find.text(steps[1]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(player(tester).time, closeTo(join.steps[1].start + 100, 20));
    await save(tester, 'player-step2');
    await tester.pump(Duration(milliseconds: join.total.round()));
    await tester.pump();
    expect(player(tester).state, GuidePlayback.ended);
    expect(find.text(trKey('uiGuideReplay')), findsOneWidget);
    await tester.pumpAndSettle();
    expect(player(tester).time, join.total, reason: '播完就停，不循環');
    await save(tester, 'player-ended');
  });

  testWidgets('捲出畫面、到背景就停，回來接著播', (tester) async {
    await open(tester, tail: 3000);
    await tester.pump(const Duration(milliseconds: 600));
    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    position.jumpTo(1500);
    await tester.pump();
    final stopped = player(tester).time;
    await tester.pump(const Duration(seconds: 1));
    expect(player(tester).time, stopped);
    position.jumpTo(0);
    await tester.pump(); // 排好版才知道看得到
    await tester.pump(); // 計時器的第一格是 0
    await tester.pump(const Duration(milliseconds: 300));
    expect(player(tester).time, greaterThan(stopped));
    final before = player(tester).time;
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump(const Duration(seconds: 3));
    expect(player(tester).time, closeTo(before, 20));
    for (final state in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(player(tester).time, inInclusiveRange(before + 200, before + 420));
  });

  testWidgets('字放大後圖在畫面外：按某一步先捲回圖，看得到才開始播', (tester) async {
    await open(tester, auto: false, scale: 2, tail: 2000);
    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    final third = find.text(steps[2]);
    await tester.ensureVisible(third);
    await tester.pump();
    position.jumpTo(tester.getBottomLeft(find.byType(GuideStage)).dy + position.pixels + 1);
    await tester.pump();
    await tester.tap(third);
    await tester.pump();
    final started = player(tester).time;
    expect(started, join.steps[2].start);
    await tester.pump(const Duration(milliseconds: 40));
    expect(player(tester).time, started, reason: '還看不到，先不播');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getTopLeft(find.byType(GuideStage)).dy, greaterThanOrEqualTo(0));
    expect(player(tester).time, greaterThan(started));
    expect(player(tester).state, GuidePlayback.playing);
  });

  testWidgets('整段播完，每個字只排一次，離開後全部釋放', (tester) async {
    final alive = <Object>{};
    var made = 0;
    void count(ObjectEvent event) {
      if (event.object is! TextPainter) return;
      if (event is ObjectCreated) {
        made++;
        alive.add(event.object);
      } else if (event is ObjectDisposed) {
        alive.remove(event.object);
      }
    }
    await tester.runAsync(loadAppFonts);
    await tester.runAsync(() async => join = await GuideTimeline.load('join'));
    final time = ValueNotifier(0.0);
    FlutterMemoryAllocations.instance.addListener(count);
    addTearDown(() => FlutterMemoryAllocations.instance.removeListener(count));
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: ValueListenableBuilder(
            valueListenable: time,
            builder: (_, at, _) => GuideStage(timeline: join, time: AlwaysStoppedAnimation(at), hour: 12),
          ),
        ),
      ),
    );
    for (var at = 0.0; at < join.total; at += 16) {
      time.value = at;
      await tester.pump();
    }
    expect(made, inInclusiveRange(10, 90), reason: '含透明度的話，淡入淡出的每一格都是新的');
    await tester.pumpWidget(const SizedBox());
    expect(alive, isEmpty);
    time.dispose();
  });

  testWidgets('減少動態效果時是三張靜態圖', (tester) async {
    tester.binding.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(reduceMotion: true);
    addTearDown(tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await open(tester);
    expect(find.byType(GuideStage), findsNWidgets(3));
    expect(find.text(trKey('uiGuidePause')), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await save(tester, 'player-reduced');
  });

  testWidgets('兩倍字級圖還在，報讀讀得到同樣的步驟', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester, auto: false, scale: 2, look: Brightness.dark);
    expect(tester.takeException(), isNull);
    expect(find.byType(GuideStage), findsOneWidget);
    await save(tester, 'player-200');
    final labels = <String>[];
    void walk(SemanticsNode node) {
      if (node.label.isNotEmpty) labels.add('${node.label}${node.flagsCollection.isButton ? '（按鈕）' : ''}');
      node.visitChildren((child) { walk(child); return true; });
    }
    walk(tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
    for (final step in steps) {
      expect(labels.any((l) => l.contains(step)), isTrue);
    }
    expect(labels.any((l) => l.contains('阿宏')), isFalse, reason: '圖裡的字不重複念');
    semantics.dispose();
  });

  testWidgets('每一段都畫得出來，圖示沒有缺', (tester) async {
    await tester.runAsync(loadAppFonts);
    final files = Directory('assets/guide').listSync().map((f) => f.uri.pathSegments.last.replaceAll('.json', '')).toList();
    final broken = <String>[];
    for (final id in files) {
      late GuideTimeline timeline;
      await tester.runAsync(() async => timeline = await GuideTimeline.load(id));
      for (var t = 0.0; t <= timeline.total; t += timeline.total / 12) {
        await tester.pumpWidget(MaterialApp(theme: buildAssetPilotTheme(Brightness.light), home: Center(child: SizedBox(width: 320, child: GuideStage(timeline: timeline, time: AlwaysStoppedAnimation(t), hour: 12)))));
        if (tester.takeException() != null) broken.add('$id@$t');
      }
    }
    expect(broken, isEmpty);
    expect(files, unorderedEquals([for (final lesson in guideLessons) lesson.id]));
  });
}
