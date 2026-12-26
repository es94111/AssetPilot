import 'package:assetpilot/generated/design_tokens.dart';
import 'package:assetpilot/ui/charts/chart_scrub.dart';
import 'package:assetpilot/ui/charts/charts.dart';
import 'package:assetpilot/ui/charts/route_painter.dart';
import 'package:assetpilot/ui/charts/route_scene.dart';
import 'package:assetpilot/ui/charts/segments.dart';
import 'package:assetpilot/ui/charts/sky_hero.dart' show ApSkyBar;
import 'package:assetpilot/ui/charts/sky_painter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final dates = [for (var m = 1; m <= 12; m++) DateTime(2026, m + 1, 0)];
const values = [
  1398200, 1421500, 1467900, 1452300, 1519800, 1573400, //
  1612300, 1664800, 1701200, 1748900, 1817164, 1859344,
];

Widget app(
  Widget child, {
  bool still = true,
  double text = 1,
  bool scroll = true,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Builder(
    builder: (context) => MediaQuery(
      data: MediaQueryData.fromView(
        View.of(context),
      ).copyWith(disableAnimations: still, textScaler: TextScaler.linear(text)),
      child: scroll
          ? SingleChildScrollView(
              child: Column(children: [child, const SizedBox(height: 2000)]),
            )
          : child,
    ),
  ),
);

ApLine line({bool hidden = false, List<num?> data = values}) => ApLine(
  dates: dates.take(data.length).toList(),
  monthly: true,
  hidden: hidden,
  summary: '比上月底多 42,180',
  series: [ApLineSeries(name: '總資產', values: data)],
);

ApRouteData route() => ApRouteData(
  year: 2026,
  month: 12,
  daily: List.filled(24, 1000),
  previousDaily: List.filled(30, 900),
  today: 24,
  budget: 45000,
  fixedLeft: 2000,
);

SemanticsNode chart(WidgetTester t) =>
    t.getSemantics(find.byType(ApChartScrub));

void main() {
  testWidgets('水平拖曳看數值，放手 2 秒後恢復結論', (t) async {
    await t.pumpWidget(app(line()));
    expect(find.text('比上月底多 42,180'), findsOneWidget);
    final box = t.getRect(find.byType(ApChartScrub));
    final g = await t.startGesture(box.center);
    await g.moveBy(const Offset(12, 0));
    await g.moveTo(Offset(box.right - 5, box.center.dy));
    await t.pump();
    expect(find.textContaining('2026 年 12 月'), findsWidgets);
    expect(find.text('1,859,344'), findsWidgets);
    await g.up();
    await t.pump(const Duration(milliseconds: 1900));
    expect(find.text('比上月底多 42,180'), findsOneWidget, reason: '還沒 2 秒');
    await t.pump(const Duration(milliseconds: 200));
    final shown = t.widget<ApChartScrub>(find.byType(ApChartScrub));
    expect(shown.selected, isNull);
  });

  testWidgets('在圖上垂直滑動仍然捲頁，不會選到點', (t) async {
    await t.pumpWidget(app(line()));
    await t.dragFrom(
      t.getCenter(find.byType(ApChartScrub)),
      const Offset(10, -300),
    );
    await t.pump();
    final scroll = t.state<ScrollableState>(find.byType(Scrollable).first);
    expect(scroll.position.pixels, greaterThan(200));
    expect(t.widget<ApChartScrub>(find.byType(ApChartScrub)).selected, isNull);
  });

  test('iPhone 左緣 20 留給返回手勢', () {
    bool ok(double x, TargetPlatform p) => scrubAllowedAt(x, 393, platform: p);
    expect(ok(12, TargetPlatform.iOS), isFalse);
    expect(ok(24, TargetPlatform.iOS), isTrue);
    expect(ok(12, TargetPlatform.android), isTrue);
    expect(
      scrubAllowedAt(
        385,
        393,
        platform: TargetPlatform.android,
        gestureInsets: const EdgeInsets.symmetric(horizontal: 24),
      ),
      isFalse,
    );
  });

  testWidgets('從左緣開始拖不會接手', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await t.pumpWidget(app(line()));
    final y = t.getCenter(find.byType(ApChartScrub)).dy;
    final g = await t.startGesture(Offset(8, y));
    await g.moveBy(const Offset(40, 0));
    await g.moveBy(const Offset(40, 0));
    await t.pump();
    expect(t.widget<ApChartScrub>(find.byType(ApChartScrub)).selected, isNull);
    await g.up();
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('報讀：一句摘要，往前往後可以念每一點', (t) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(app(line()));
    expect(chart(t).label, contains('總資產最新 1,859,344'));
    expect(chart(t).value, '2026 年 12 月，1,859,344');
    t.semantics.decrease(find.semantics.byValue('2026 年 12 月，1,859,344'));
    await t.pump();
    expect(chart(t).value, '2026 年 11 月，1,817,164');
    handle.dispose();
  });

  testWidgets('鍵盤左右鍵、Home 可以移動', (t) async {
    await t.pumpWidget(app(line()));
    Focus.of(
      t.element(
        find
            .descendant(
              of: find.byType(ApChartScrub),
              matching: find.byType(MouseRegion),
            )
            .first,
      ),
    ).requestFocus();
    await t.pump();
    int? at() => t.widget<ApChartScrub>(find.byType(ApChartScrub)).selected;
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    expect(at(), 11);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    expect(at(), 10);
    await t.sendKeyEvent(LogicalKeyboardKey.home);
    await t.pump();
    expect(at(), 0);
  });

  testWidgets('看表格和圖是同一份資料，最新的在最上面', (t) async {
    await t.pumpWidget(app(line()));
    await t.tap(find.text('看表格'));
    await t.pump();
    Finder cell(String text) => find.descendant(
      of: find.byType(ApChartTableView),
      matching: find.text(text),
    );
    expect(cell('1,859,344'), findsOneWidget);
    expect(
      t.getTopLeft(cell('2026 年 12 月')).dy,
      lessThan(t.getTopLeft(cell('2026 年 11 月')).dy),
    );
    expect(find.byType(ApChartScrub), findsNothing);
    await t.tap(find.text('看圖'));
    await t.pump();
    expect(find.byType(ApChartScrub), findsOneWidget);
  });

  testWidgets('隱藏金額：畫面與報讀都沒有數字', (t) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(
      app(
        Column(
          children: [
            line(hidden: true),
            ApRoute(data: route(), hidden: true),
            ApSegments(
              hidden: true,
              items: const [
                ApSegment(id: 'a', name: '居住', value: 8000, color: _a),
                ApSegment(id: 'b', name: '餐飲', value: 2000, color: _b),
              ],
            ),
            ApHeatmap(
              year: 2026,
              month: 12,
              daily: const [18185, 342],
              today: 2,
              hidden: true,
            ),
          ],
        ),
      ),
    );
    final secrets = RegExp(r'\d,\d{3}|萬|18185|342');
    final seen = <String>[];
    void walk(SemanticsNode n) {
      seen.add('${n.label} ${n.value} ${n.increasedValue} ${n.decreasedValue}');
      n.visitChildren((c) {
        walk(c);
        return true;
      });
    }

    var root = t.getSemantics(find.byType(SingleChildScrollView));
    while (root.parent != null) {
      root = root.parent!;
    }
    walk(root);
    for (final r in t.widgetList<RichText>(find.byType(RichText))) {
      seen.add(r.text.toPlainText());
    }
    expect(seen.where(secrets.hasMatch), isEmpty);
    expect(seen.join(), contains('•••••'));
    handle.dispose();
  });

  testWidgets('沒有資料、讀取中、讀取失敗、只有一筆', (t) async {
    await t.pumpWidget(app(line(data: const [])));
    expect(find.text('這段期間沒有資料'), findsOneWidget);

    var tries = 0;
    await t.pumpWidget(
      app(
        ApLine(
          dates: const [],
          series: const [ApLineSeries(name: 'a', values: [])],
          state: ApChartState.failed(onRetry: () => tries++),
        ),
      ),
    );
    await t.tap(find.text('再試一次'));
    expect(tries, 1);

    await t.pumpWidget(app(line(data: const [null, 500])));
    expect(find.text('500'), findsOneWidget);
    expect(find.byType(ApChartScrub), findsNothing);

    await t.pumpWidget(
      app(const ApRoute(data: null, state: ApChartState.loading())),
    );
    await t.pump(const Duration(milliseconds: 400));
    expect(t.takeException(), isNull);
  });

  group('航線上的字', () {
    ApRouteData data({int? today, required int month, num budget = 45000}) =>
        ApRouteData(
          year: 2026,
          month: month,
          daily: List.filled(today ?? 30, 1000),
          previousDaily: List.filled(31, 900),
          today: today,
          budget: budget,
          fixedLeft: 2000,
        );

    Future<ApRouteScene> scene(WidgetTester t, ApRouteData data) async {
      await t.pumpWidget(
        app(
          Center(
            child: SizedBox(
              width: 361,
              child: ApRoute(
                data: data,
                note: const [(text: '看是哪些分類', strong: false)],
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      return t
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<ApRoutePainter>()
          .single
          .scene;
    }

    String? words(ApRouteScene scene, String id) => scene.labels
        .where((label) => label.id == id)
        .firstOrNull
        ?.painter
        .plainText;

    testWidgets('看過去的月份時，虛線寫月份，不寫「上月」', (t) async {
      expect(
        words(await scene(t, data(month: 12, today: 24)), 'previous'),
        '上月',
      );
      expect(words(await scene(t, data(month: 11)), 'previous'), '10 月');
      expect(words(await scene(t, data(month: 1)), 'previous'), '12 月');

      for (final (d, name) in [
        (data(month: 12, today: 24), '上月同日'),
        (data(month: 11), '10 月同日'),
      ]) {
        await t.pumpWidget(app(ApRouteTable(data: d)));
        expect(find.text(name), findsOneWidget);
      }
    });

    testWidgets('會超出時，「預算」和上面那句話至少隔 8', (t) async {
      for (final budget in [25000, 25900, 23000, 12000]) {
        final s = await scene(t, data(month: 12, today: 24, budget: budget));
        final label = s.labels.singleWhere((label) => label.id == 'budget');
        final note = t.getSize(find.textContaining('看是哪些分類')).height;
        expect(
          label.rect.top,
          greaterThanOrEqualTo(-s.origin + note + 8),
          reason: '預算 $budget',
        );
      }
    });
  });

  testWidgets('動畫只播一次，資料更新不重播；減少動態時直接顯示', (t) async {
    double progress() => t
        .widgetList<ApReveal>(find.byType(ApReveal))
        .map((_) => _progress(t))
        .single;
    await t.pumpWidget(app(line(), still: false));
    expect(progress(), lessThan(1));
    await t.pump(const Duration(milliseconds: 400));
    expect(progress(), 1);
    await t.pumpWidget(
      app(line(data: [...values.take(11), 1900000]), still: false),
    );
    await t.pump(const Duration(milliseconds: 16));
    expect(progress(), 1);

    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(app(line()));
    expect(progress(), 1);
  });

  testWidgets('各種寬度與字級都不會溢出', (t) async {
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    for (final width in [360.0, 393.0, 412.0, 834.0]) {
      for (final text in [1.0, 2.0]) {
        t.view.physicalSize = Size(width, 900);
        await t.pumpWidget(
          app(
            text: text,
            Column(
              children: [
                ApRoute(data: route()),
                line(),
                ApBars(
                  labels: const ['11月', '12月'],
                  series: const [
                    ApBarSeries(name: '收入', values: [987654321, 123456789]),
                    ApBarSeries(name: '支出', values: [876543210, null]),
                  ],
                ),
                const ApHeatmap(year: 2026, month: 12, daily: [1, 2, 3]),
                const ApSpark(values: [1, null, 3]),
              ],
            ),
          ),
        );
        expect(t.takeException(), isNull, reason: '$width × $text');
      }
    }
  });

  testWidgets('月曆格：每一天都念得到，再點一次打開明細', (t) async {
    final handle = t.ensureSemantics();
    int? opened;
    await t.pumpWidget(
      app(
        ApHeatmap(
          year: 2026,
          month: 12,
          daily: const [18185, 0, 268],
          today: 3,
          onOpenDay: (d) => opened = d,
        ),
      ),
    );
    expect(find.bySemanticsLabel('12 月 1 日 週二，支出 18,185'), findsOneWidget);
    expect(find.bySemanticsLabel('12 月 2 日 週三，沒有花錢'), findsOneWidget);
    expect(find.bySemanticsLabel('12 月 3 日 週四，今天，支出 268'), findsOneWidget);
    expect(find.bySemanticsLabel('12 月 9 日 週三，還沒到'), findsOneWidget);
    await t.tap(find.text('3'), warnIfMissed: false);
    await t.pump();
    expect(opened, isNull);
    expect(find.text('268'), findsWidgets);
    await t.tap(find.text('3'), warnIfMissed: false);
    expect(opened, 3);
    await t.pump(const Duration(seconds: 3));
    handle.dispose();
  });

  testWidgets('月曆格：頁面記住選了哪一天，過了讀數的時間再點也會打開', (t) async {
    int? chosen, opened;
    await t.pumpWidget(
      app(
        StatefulBuilder(
          builder: (context, setState) => ApHeatmap(
            year: 2026,
            month: 12,
            daily: const [18185, 0, 268],
            today: 3,
            selected: chosen,
            onSelectDay: (d) => setState(() => chosen = d),
            onOpenDay: (d) => opened = d,
          ),
        ),
      ),
    );
    await t.tap(find.text('9'), warnIfMissed: false);
    await t.pump();
    expect((chosen, opened), (9, null), reason: '還沒到的也能選');
    await t.tap(find.text('9'), warnIfMissed: false);
    expect(opened, isNull, reason: '還沒到的不打開');
    await t.tap(find.text('1'), warnIfMissed: false);
    await t.pump(const Duration(seconds: 3));
    expect((chosen, opened), (1, null));
    await t.tap(find.text('1'), warnIfMissed: false);
    expect(opened, 1);
    await t.pump(const Duration(seconds: 3));
    await t.tap(find.text('看表格'));
    await t.pump();
    expect(find.text('12/1 週二'), findsOneWidget);
    expect(find.text('12/2 週三'), findsNothing, reason: '只列有花錢的');
  });

  group('前 5 名加其他', () {
    ApSegment s(String id, num v, [Color c = _a]) =>
        ApSegment(id: id, name: id, value: v, color: c);

    test('排序、併入其他、撞色換掉、小於 2% 併掉', () {
      final out = topSegments([
        s('a', 10),
        s('b', 50),
        s('c', 20),
        s('d', 9),
        s('e', 8),
        s('f', 5),
        s('g', 4),
        s('z', 0),
      ], ApPalette.light);
      expect(out.map((e) => e.name), ['b', 'c', 'a', 'd', 'e', '其他 2 類']);
      expect(out.map((e) => e.color).toSet(), hasLength(6));
      expect(out.last.value, 9);

      final small = topSegments([
        s('a', 990),
        s('b', 9),
        s('c', 1),
      ], ApPalette.light);
      expect(small.map((e) => e.name), ['a', '其他 2 類']);
      expect(
        topSegments([s('a', 99), s('b', 1)], ApPalette.light).last.id,
        'b',
      );
      expect(topSegments([], ApPalette.light), isEmpty);
    });

    test('本來就叫「其他」的分類併進最後一項，不會同時出現兩個其他', () {
      final gray = ApPalette.light.catOther;
      final out = topSegments([
        s('a', 500),
        s('misc', 300, gray),
        s('b', 100, _b),
        s('c', 5),
      ], ApPalette.light);
      expect(out.map((e) => e.name), ['a', 'b', '其他 2 類']);
      expect(out.last.value, 305);

      final only = topSegments([
        s('misc', 300, gray),
        s('a', 100),
      ], ApPalette.light);
      expect(only.map((e) => e.id), ['a', 'misc']);
      expect(
        topSegments([s('misc', 300, gray)], ApPalette.light).single.id,
        'misc',
      );
    });

    test('很小的一段也看得到，加起來剛好滿寬', () {
      final rects = segmentRects([0.99, 0.005, 0.005], 300);
      expect(rects.last.$2, closeTo(300, 1e-6));
      expect(rects[1].$2 - rects[1].$1, 4);
    });
  });

  group('天空', () {
    test('依時間換四種，深色主題固定夜晚', () {
      expect(apSkyFor(6, Brightness.light), ApSky.dawn);
      expect(apSkyFor(14.5, Brightness.light), ApSky.day);
      expect(apSkyFor(17, Brightness.light), ApSky.dusk);
      expect(apSkyFor(23, Brightness.light), ApSky.night);
      expect(apSkyFor(14.5, Brightness.dark), ApSky.night);
    });

    testWidgets('捲動時天空不重畫，頂欄與狀態列跟著換', (t) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await t.pumpWidget(
        app(
          scroll: false,
          ApSkyPage(
            hour: 22,
            controller: controller,
            barBuilder: (_, color) =>
                Text('帳本', style: TextStyle(color: color)),
            hero: ApRoute(data: route()),
            slivers: [
              SliverList.builder(
                itemCount: 40,
                itemBuilder: (_, i) => SizedBox(height: 80, child: Text('$i')),
              ),
            ],
          ),
        ),
      );
      ApSkyBar bar() => t.widget(find.byType(ApSkyBar));
      SystemUiOverlayStyle status() => t
          .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
            find.byWidgetPredicate(
              (w) => w is AnnotatedRegion<SystemUiOverlayStyle>,
            ),
          )
          .value;
      final sky = t.renderObject(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is ApSkyPainter,
        ),
      );
      expect(bar().coverage, 0);
      expect(status().statusBarIconBrightness, Brightness.light);

      for (var y = 2.0; y < 60; y += 7) {
        controller.jumpTo(y);
        await t.pump(null, EnginePhase.compositingBits);
        expect(sky.debugNeedsPaint, isFalse);
        await t.pump();
      }
      expect(bar().coverage, 1);
      expect(bar().leftSky, isFalse);

      controller.jumpTo(1200);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(bar().leftSky, isTrue);
      expect(status().statusBarIconBrightness, Brightness.dark);

      controller.jumpTo(0);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(bar().leftSky, isFalse);
      expect(bar().coverage, 0);
    });
  });
}

const _a = Color(0xFF112233);
const _b = Color(0xFF445566);

double _progress(WidgetTester t) {
  // 重畫時傳給畫筆的進度
  final paint = t
      .widgetList<CustomPaint>(
        find.descendant(
          of: find.byType(ApReveal),
          matching: find.byType(CustomPaint),
        ),
      )
      .first;
  return (paint.painter! as dynamic).progress as double;
}
