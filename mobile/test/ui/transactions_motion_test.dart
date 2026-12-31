// 清單的動態：刪掉的收起來、新的展開並亮一下；整批進來與減少動態時不動。
import 'package:assetpilot/generated/design_tokens.dart';
import 'package:assetpilot/ledger_changes.dart';
import 'package:assetpilot/screens/transactions/tx_row.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:assetpilot/ui/ui.dart' show ApSwap;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'tx_fixture.dart';

Finder row(String id) =>
    find.byWidgetPredicate((widget) => widget is TxRow && widget.tx.id == id);

Future<TxServer> show(WidgetTester t) async {
  t.view.physicalSize = const Size(400, 850);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final server = TxServer();
  await server.install();
  await t.pumpWidget(const MaterialApp(home: TransactionsScreen()));
  await t.pumpAndSettle();
  return server;
}

/// 別的地方記了幾筆，這一頁重讀。
Future<void> arrive(WidgetTester t, TxServer server, int count) async {
  server.rows = [
    for (var i = 0; i < count; i++)
      tx('new$i', '2026-12-24', 120 + i, 'lunch', 'cash', '新的 $i', {
        'updatedAt': 2000 + i,
      }),
    ...server.rows,
  ];
  ledgerChanges.value++;
  await t.pump(const Duration(milliseconds: 300)); // ledgerRevision 的等待
  await t.pump();
  await t.pump();
}

double height(WidgetTester t, String id) => t
    .getSize(
      find.ancestor(of: row(id), matching: find.byType(SizeTransition)).first,
    )
    .height;

bool marked(WidgetTester t, String id) => t.widget<TxRow>(row(id)).glow != null;

void main() {
  testWidgets('平板：換看另一筆，右半邊淡入；同一筆重讀時不動', (t) async {
    final server = await show(t);
    t.view.physicalSize = const Size(1194, 834);
    await t.pumpAndSettle();
    double shown() => t
        .widget<FadeTransition>(
          find
              .descendant(
                of: find.byType(ApSwap),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;
    await t.tap(row('dumpling'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 30));
    expect(shown(), lessThan(1));
    await t.pumpAndSettle();
    expect(shown(), 1);
    await arrive(t, server, 1);
    expect(shown(), 1);
    await t.pumpAndSettle();
  });

  testWidgets('左滑刪除：伺服器確認後馬上看不到，位置收起來，再重讀', (t) async {
    final server = await show(t);
    await t.fling(row('dumpling'), const Offset(-390, 0), 5000);
    await t.pumpAndSettle();
    await t.tap(find.text('刪除'));
    await t.pumpAndSettle();
    await t.tap(find.text('刪除').last);
    await t.pump(); // 送出
    await t.pump();
    await t.pump(const Duration(milliseconds: 40));
    expect(find.text('已刪除'), findsOneWidget);
    expect(
      find.ancestor(
        of: row('dumpling'),
        matching: find.byWidgetPredicate((w) => w is Visibility && !w.visible),
      ),
      findsOneWidget,
      reason: '帳上已經沒有了，看不到也按不到',
    );
    expect(height(t, 'dumpling'), inExclusiveRange(0, 60));
    await t.pump(ApTime.expand);
    await t.pump();
    expect(row('dumpling'), findsNothing);
    await t.pumpAndSettle();
    expect(row('dumpling'), findsNothing);
    expect(server.rows.any((item) => item['id'] == 'dumpling'), isFalse);
  });

  testWidgets('新的一筆讓出位置並亮 1.6 秒，途中左滑打開的不會被重設', (t) async {
    final server = await show(t);
    await arrive(t, server, 1);
    await t.pump(const Duration(milliseconds: 40));
    expect(height(t, 'new0'), inExclusiveRange(0, 60));
    expect(marked(t, 'new0'), isTrue);
    expect(marked(t, 'dumpling'), isFalse);
    await t.pump(const Duration(milliseconds: 200));
    expect(height(t, 'new0'), greaterThan(60));
    await t.fling(row('new0'), const Offset(-390, 0), 5000);
    await t.pump(const Duration(milliseconds: 1600));
    await t.pump();
    expect(marked(t, 'new0'), isFalse);
    expect(find.text('改分類'), findsOneWidget, reason: '還是打開的');
  });

  testWidgets('改過的一筆只亮，不移動；下一頁遞補的不亮', (t) async {
    final server = await show(t);
    server.rows = [
      for (final item in server.rows)
        item['id'] == 'egg' ? {...item, 'amount': 99, 'updatedAt': 3000} : item,
      tx('old', '2026-12-01', 10, 'lunch', 'cash', '很久以前'),
    ];
    ledgerChanges.value++;
    await t.pump(const Duration(milliseconds: 300));
    await t.pump();
    await t.pump(const Duration(milliseconds: 40));
    expect(marked(t, 'egg'), isTrue);
    expect(height(t, 'egg'), greaterThan(60));
    expect(marked(t, 'metro'), isFalse);
    await t.pumpAndSettle();
  });

  testWidgets('一次進來很多筆就直接換', (t) async {
    final server = await show(t);
    await arrive(t, server, 4);
    expect(row('new0'), findsOneWidget);
    expect(marked(t, 'new0'), isFalse);
  });

  testWidgets('減少動態：不移動，標示照樣停 1.6 秒', (t) async {
    t.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
      t.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    final server = await show(t);
    await arrive(t, server, 1);
    expect(height(t, 'new0'), greaterThan(60));
    await t.pump(const Duration(milliseconds: 1500));
    expect(marked(t, 'new0'), isTrue);
    await t.pump(const Duration(milliseconds: 200));
    await t.pump();
    expect(marked(t, 'new0'), isFalse);
  });
}
