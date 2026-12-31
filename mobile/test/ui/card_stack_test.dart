// 會增減的卡片：收起來以後下面的內容會移上來，連按兩下的第二下不能打開剛好移上來的東西。
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late List<String> tapped;
  late ValueNotifier<bool> shown;
  late ScrollController scroll;

  /// 一張有「收起來」的卡片，下面是一列一列點得開的交易。
  Future<void> open(WidgetTester tester, {bool still = false}) async {
    tapped = [];
    shown = ValueNotifier(true);
    scroll = ScrollController();
    addTearDown(shown.dispose);
    addTearDown(scroll.dispose);
    tester.view
      ..physicalSize = const Size(390, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: ApMotionScope(child: child!),
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            controller: scroll,
            child: Column(
              children: [
                ValueListenableBuilder(
                  valueListenable: shown,
                  builder: (_, on, _) => ApCardStack(
                    cards: [
                      if (on)
                        SizedBox(
                          key: const ValueKey('card'),
                          height: 160,
                          child: Center(
                            child: Builder(
                              builder: (context) => ApButton(
                                label: '收起來',
                                onPressed: () {
                                  apHoldTap(context);
                                  tapped.add('收起來');
                                  shown.value = false;
                                },
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                for (var i = 0; i < 20; i++)
                  InkWell(
                    onTap: () => tapped.add('第 $i 筆'),
                    child: SizedBox(
                      height: 72,
                      width: double.infinity,
                      child: Text('第 $i 筆'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// 收起來那顆按鈕的位置，收完以後那裡是一筆交易。
  Future<Offset> putAway(WidgetTester tester) async {
    final at = tester.getCenter(find.text('收起來'));
    await tester.tapAt(at);
    await tester.pump();
    return at;
  }

  for (final still in [false, true]) {
    for (final wait in [60, 150, 300, 450]) {
      testWidgets('隔 $wait 毫秒的第二下不算${still ? '（減少動態）' : ''}', (tester) async {
        await open(tester, still: still);
        final at = await putAway(tester);
        await tester.pump(Duration(milliseconds: wait));
        await tester.tapAt(at + const Offset(6, -4));
        await tester.pumpAndSettle();
        expect(tapped, ['收起來']);

        // 之後同一個地方照常。
        await tester.pump(const Duration(milliseconds: 700));
        await tester.tapAt(at);
        await tester.pumpAndSettle();
        expect(tapped, ['收起來', matches(r'第 \d 筆')]);
      });
    }
  }

  testWidgets('馬上點別的地方照常，之後回來點原本的地方也照常', (tester) async {
    await open(tester);
    final at = await putAway(tester);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(at + const Offset(0, 200));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(tapped, hasLength(3));
  });

  testWidgets('馬上從同一個地方滑動，照樣會捲', (tester) async {
    await open(tester);
    final at = await putAway(tester);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.dragFrom(at, const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(20));
    expect(tapped, ['收起來']);
  });

  testWidgets('卡片自己不見時，正在連按的都算', (tester) async {
    await open(tester);
    const at = Offset(195, 300);
    for (var i = 0; i < 4; i++) {
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 100));
      if (i == 0) shown.value = false; // 例如換了月份，或對方把邀請收回去
    }
    await tester.pumpAndSettle();
    expect(tapped, hasLength(4));
  });
}
