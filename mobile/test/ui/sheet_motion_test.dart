// 面板開關的手感：按了馬上動、放手後接著手指的速度、減少動態時直接切換。
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/page_transitions.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final sheet = find.byType(ApSheet);

  Future<double> open(WidgetTester tester, {bool canPop = true}) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => apShowSheet<void>(
              context,
              title: '分類',
              builder: (_) => PopScope(
                canPop: canPop,
                child: const SizedBox(height: 400, width: 400),
              ),
            ),
            child: const Text('打開'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打開'));
    await tester.pumpAndSettle();
    return tester.getTopLeft(sheet).dy;
  }

  testWidgets('按關閉後三格就走完大半', (tester) async {
    final top = await open(tester);
    await tester.tap(find.byIcon(ApIcons.x));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    expect(tester.getTopLeft(sheet).dy - top, greaterThan((800 - top) * .6));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
  });

  testWidgets('拉到一半放手，第一格不會突然衝出去', (tester) async {
    final top = await open(tester);
    final finger = await tester.startGesture(Offset(200, top + 10));
    for (var i = 1; i <= 10; i++) {
      await finger.moveBy(
        const Offset(0, 28),
        timeStamp: Duration(milliseconds: 60 * i),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
    await finger.up(timeStamp: const Duration(milliseconds: 600));
    await tester.pump();
    final at = tester.getTopLeft(sheet).dy;
    await tester.pump(const Duration(milliseconds: 8));
    // 手指每秒約 470，8 毫秒走 4。原本固定 150 毫秒關完，這裡會是 26。
    expect(tester.getTopLeft(sheet).dy - at, lessThan(10));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
  });

  testWidgets('內容不讓關的時候，往下拉會彈回原位', (tester) async {
    final top = await open(tester, canPop: false);
    await tester.fling(sheet, const Offset(0, 300), 2000);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(sheet).dy, top);
  });

  testWidgets('教學換到下一課：兩課的字不會同時看得到', (tester) async {
    Future<void> show(int index) => tester.pumpWidget(
      MaterialApp(
        home: ApStep(index: index, child: Text('第 $index 課')),
      ),
    );
    double shown(String text) => tester
        .widget<FadeTransition>(
          find
              .ancestor(
                of: find.text(text),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;
    await show(1);
    await show(2);
    for (var t = 0; t < 280; t += 20) {
      if (find.text('第 1 課').evaluate().isNotEmpty) {
        expect(shown('第 1 課') * shown('第 2 課'), 0, reason: '$t');
      }
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    expect(find.text('第 1 課'), findsNothing);
    expect(shown('第 2 課'), 1);
  });

  testWidgets('登入頁淡掉，登出馬上收掉', (tester) async {
    Future<void> show(String page, {required bool fades}) => tester.pumpWidget(
      MaterialApp(
        home: ApFadeAway(
          fades: fades,
          child: Text(key: ValueKey(page), page),
        ),
      ),
    );
    await show('登入', fades: true);
    await show('首頁', fades: false);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('登入'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('登入'), findsNothing);
    await show('登入', fades: true);
    await tester.pump();
    expect(find.text('首頁'), findsNothing);
  });
}
