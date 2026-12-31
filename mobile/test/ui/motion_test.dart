// 元件的動態：只在內容變了才動、減少動態時直接到位、隱藏金額不留下舊數字。
import 'dart:async';

import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget app(Widget child, {bool still = false}) => MaterialApp(
  theme: buildAssetPilotTheme(Brightness.light),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still),
      child: Scaffold(body: Center(child: child)),
    ),
  ),
);

Widget total(num value, {String subject = '12 月', bool still = false}) =>
    app(ApMoney.hero(value, key: ValueKey(subject), live: true), still: still);

/// 畫面上所有的字。
List<String> texts(WidgetTester t) => [
  for (final w in t.widgetList<RichText>(find.byType(RichText)))
    w.text.toPlainText(),
];

/// 數字後面有沒有鋪底色。
bool lit(WidgetTester t) {
  final live = find.byType(ApLive);
  if (live.evaluate().isEmpty) return false;
  final box = t.renderObject(live);
  return paintsExactlyCountTimes(#drawRRect, 1).matches(box, {});
}

/// 進度條現在畫到哪裡。
num shown(WidgetTester t) {
  final paint = t.widget<CustomPaint>(
    find.descendant(
      of: find.byType(ApProgress),
      matching: find.byType(CustomPaint),
    ),
  );
  return (paint.painter! as dynamic).value as num;
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await setAmountsHidden(false);
  });

  testWidgets('平板右半邊：第一次出現不動，換另一筆才淡入，減少動態時直接換', (t) async {
    Widget pane(String id, {bool still = false}) => app(
      ApSwap(
        id: id,
        child: Text(id, key: ValueKey(id)),
      ),
      still: still,
    );
    double opacity() => t
        .widget<FadeTransition>(
          find.descendant(
            of: find.byType(ApSwap),
            matching: find.byType(FadeTransition),
          ),
        )
        .opacity
        .value;
    await t.pumpWidget(pane('午餐'));
    expect(opacity(), 1);
    await t.pumpWidget(pane('午餐')); // 同一筆的內容更新，不動
    expect(opacity(), 1);
    await t.pumpWidget(pane('晚餐'));
    expect(find.text('午餐'), findsNothing);
    expect(opacity(), closeTo(.64, .01), reason: '不從 0 開始，才不會閃一下空白');
    await t.pump(ApTime.toggle);
    expect(opacity(), 1);
    await t.pumpWidget(pane('宵夜', still: true));
    expect(opacity(), 1);
  });

  testWidgets('確認視窗：打開 220 毫秒、關閉 150 毫秒，減少動態時直接出現', (t) async {
    late BuildContext context;
    Widget page({bool still = false}) => app(
      Builder(
        builder: (inner) {
          context = inner;
          return const SizedBox();
        },
      ),
      still: still,
    );
    // 視窗自己那一層的淡入。
    double seen() => t
        .widgetList<FadeTransition>(
          find.ancestor(
            of: find.byType(AlertDialog),
            matching: find.byType(FadeTransition),
          ),
        )
        .fold(1, (all, one) => all * one.opacity.value);
    Future<void> ask() async {
      unawaited(apConfirm(context, title: '刪除這筆？', confirmLabel: '刪除'));
      await t.pump();
      await t.pump();
    }

    await t.pumpWidget(page());
    await ask();
    expect(seen(), lessThan(.2));
    await t.pump(const Duration(milliseconds: 210));
    expect(seen(), inExclusiveRange(.9, 1));
    await t.pump(const Duration(milliseconds: 20));
    expect(seen(), 1);
    await t.tap(find.text('取消'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 140));
    expect(find.text('刪除這筆？'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 20));
    await t.pump();
    expect(find.text('刪除這筆？'), findsNothing);

    await t.pumpWidget(page(still: true));
    await ask();
    expect(seen(), 1);
  });

  testWidgets('第一次出現不亮；值變了直接換成新的，亮 1.6 秒', (t) async {
    await t.pumpWidget(total(7264));
    expect(lit(t), isFalse);
    await t.pumpWidget(total(7144));
    await t.pump(const Duration(milliseconds: 20));
    expect(lit(t), isTrue);
    expect(texts(t), [r'NT$ 7,144'], reason: '沒有舊的、也沒有中間的數字');
    await t.pump(const Duration(milliseconds: 1500));
    expect(lit(t), isTrue);
    await t.pump(const Duration(milliseconds: 100));
    expect(lit(t), isFalse);
  });

  testWidgets('報讀從頭到尾只有新的數字', (t) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(total(7264));
    await t.pumpWidget(total(7144));
    for (var ms = 0; ms < 1700; ms += 100) {
      expect(find.semantics.byLabel(r'NT$7,144'), findsOne);
      expect(find.semantics.byLabel(RegExp('7,264')), findsNothing);
      await t.pump(const Duration(milliseconds: 100));
    }
    handle.dispose();
  });

  testWidgets('正在亮時按下隱藏金額，下一格就看不到，也看不出有變', (t) async {
    await t.pumpWidget(total(7264));
    await t.pumpWidget(total(7144));
    await t.pump(const Duration(milliseconds: 60));
    await setAmountsHidden(true);
    await t.pump();
    expect(texts(t), ['•••••']);
    expect(find.byType(ApLive), findsNothing);
    await t.pumpWidget(total(9000));
    await setAmountsHidden(false);
    await t.pump(const Duration(milliseconds: 20));
    expect(lit(t), isFalse, reason: '隱藏時變的，打開也不補亮');
    expect(texts(t), [r'NT$ 9,000']);
  });

  testWidgets('換月份不亮；減少動態時照樣停 1.6 秒', (t) async {
    await t.pumpWidget(total(7144));
    await t.pumpWidget(total(300, subject: '11 月'));
    await t.pump(const Duration(milliseconds: 20));
    expect(lit(t), isFalse, reason: '不是同一個數字');

    // 系統移除動畫時，Flutter 會把一般的動畫縮短到 5%。
    t.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
      t.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    await t.pumpWidget(total(310, subject: '11 月', still: true));
    await t.pump(const Duration(milliseconds: 20));
    await t.pump(const Duration(milliseconds: 1500));
    expect(lit(t), isTrue);
    await t.pump(const Duration(milliseconds: 100));
    expect(lit(t), isFalse);
  });

  testWidgets('底色只到數字的寬度', (t) async {
    await t.pumpWidget(
      app(SizedBox(width: 700, child: ApMoney.hero(7264, live: true))),
    );
    expect(t.getSize(find.byType(ApLive)).width, lessThan(400));
  });

  testWidgets('展開：收起時內容不能按、不朗讀，收好後拿掉', (t) async {
    final handle = t.ensureSemantics();
    var taps = 0;
    Widget box(bool open, {bool still = false}) => app(
      ApExpand(
        open: open,
        child: TextButton(onPressed: () => taps++, child: const Text('內容')),
      ),
      still: still,
    );
    await t.pumpWidget(box(false));
    expect(find.text('內容'), findsNothing);
    await t.pumpWidget(box(true));
    await t.pump(const Duration(milliseconds: 40));
    final half = t.getSize(find.byType(ApExpand)).height;
    await t.pumpAndSettle();
    expect(half, lessThan(t.getSize(find.byType(ApExpand)).height));
    await t.pumpWidget(box(false));
    await t.pump(const Duration(milliseconds: 40));
    expect(find.semantics.byLabel('內容'), findsNothing);
    await t.tap(find.text('內容'), warnIfMissed: false);
    expect(taps, 0);
    await t.pumpAndSettle();
    expect(find.text('內容'), findsNothing);

    // 有輸入欄的要留著，填到一半收起來再打開還在。
    Widget form(bool open) =>
        app(ApExpand(open: open, keep: true, child: const TextField()));
    await t.pumpWidget(form(true));
    await t.enterText(find.byType(TextField), '寫到一半');
    await t.pumpWidget(form(false));
    await t.pumpAndSettle();
    expect(find.text('寫到一半'), findsNothing, reason: '看不到');
    await t.pumpWidget(form(true));
    await t.pumpAndSettle();
    expect(find.text('寫到一半'), findsOneWidget);
    await t.pumpWidget(const SizedBox());

    await t.pumpWidget(box(true, still: true));
    expect(find.text('內容'), findsOneWidget);
    await t.pumpWidget(box(false, still: true));
    await t.pump();
    expect(find.text('內容'), findsNothing);
    handle.dispose();
  });

  testWidgets('減少動態時，分頁、進度條、欄位錯誤、展開都是下一格就到位', (t) async {
    Widget page(bool after) => app(
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ApTabs(
            labels: const ['持股', '交易'],
            index: after ? 1 : 0,
            onChanged: (_) {},
          ),
          ApProgress(value: after ? .8 : .4),
          ApField(label: '名稱', error: after ? '還沒填' : null),
          ApDisclosure(
            title: '更多',
            open: after,
            onChanged: (_) {},
            child: const Text('內容'),
          ),
        ],
      ),
      still: true,
    );
    await t.pumpWidget(page(false));
    await t.pumpWidget(page(true));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.text('還沒填'), findsOneWidget);
    expect(find.text('內容'), findsOneWidget);
    expect(shown(t), .8);
  });

  testWidgets('按住按鈕縮小，不能按的不縮', (t) async {
    double scale() => t.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;
    await t.pumpWidget(app(ApButton(label: '存好', onPressed: () {})));
    final press = await t.startGesture(t.getCenter(find.text('存好')));
    await t.pump();
    expect(scale(), .98);
    await press.up();
    await t.pumpAndSettle();
    expect(scale(), 1);
    await t.pumpWidget(app(const ApButton(label: '存好', onPressed: null)));
    final blocked = await t.startGesture(t.getCenter(find.text('存好')));
    await t.pump();
    expect(scale(), 1);
    await blocked.up();
  });

  testWidgets('進度條第一次直接畫好，變了才走過去，朗讀一開始就是新的', (t) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(app(const ApProgress(value: .4)));
    expect(shown(t), .4);
    await t.pumpWidget(app(const ApProgress(value: .8)));
    await t.pump(const Duration(milliseconds: 40));
    expect(shown(t), inExclusiveRange(.4, .8));
    expect(find.bySemanticsLabel(RegExp('80')), findsOneWidget);
    await t.pumpAndSettle();
    expect(shown(t), .8);
    handle.dispose();
  });
}
