// 換帳本時要關掉哪些頁面。
import 'package:assetpilot/app.dart';
import 'package:assetpilot/ledger_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'plugin_mocks.dart';

void main() {
  late OpenPages pages;
  late NavigatorState navigator;

  Future<void> open(WidgetTester tester) async {
    pages = OpenPages();
    await tester.pumpWidget(
      MaterialApp(navigatorObservers: [pages], home: const Text('主畫面')),
    );
    navigator = tester.state(find.byType(Navigator));
  }

  Route<void> page(String name, {bool Function()? keep}) =>
      MaterialPageRoute(builder: (_) => _content(name, keep));

  Future<Route<void>> push(
    WidgetTester tester,
    String name, {
    bool Function()? keep,
  }) async {
    final route = page(name, keep: keep);
    navigator.push(route);
    await tester.pumpAndSettle();
    return route;
  }

  Future<void> panel(
    WidgetTester tester,
    String name, {
    bool Function()? keep,
  }) async {
    showDialog<void>(
      context: navigator.context,
      builder: (_) => _content(name, keep),
    );
    await tester.pumpAndSettle();
  }

  List<String> left() => [
    for (final element
        in find.byType(Text, skipOffstage: false).evaluate())
      (element.widget as Text).data!,
  ];

  bool yes() => true;
  bool no() => false;

  testWidgets('沒有說要留的都關掉，留著的頁面連同它的面板一起留', (tester) async {
    await open(tester);
    await push(tester, '明細');
    await push(tester, '表單', keep: yes);
    await panel(tester, '表單的面板');
    await push(tester, '清單');
    await panel(tester, '清單的對話框');
    await push(tester, '沒改過的設定', keep: no);
    expect(pages.closeOld(), isFalse);
    await tester.pumpAndSettle();
    expect(left(), ['主畫面', '表單', '表單的面板']);
  });

  testWidgets('主畫面自己的面板留著時會說', (tester) async {
    await open(tester);
    await panel(tester, '改名字', keep: yes);
    expect(pages.closeOld(), isTrue);
    await panel(tester, '確定嗎');
    expect(pages.closeOld(), isTrue);
    await tester.pumpAndSettle();
    expect(left(), ['主畫面', '改名字', '確定嗎']);

    navigator.popUntil((route) => route.isFirst);
    await push(tester, '明細');
    await panel(tester, '改名字', keep: yes);
    expect(pages.closeOld(), isFalse, reason: '面板不是主畫面的');
  });

  testWidgets('換掉的頁面也記得', (tester) async {
    await open(tester);
    await push(tester, '一');
    navigator.pushReplacement(page('二'));
    await tester.pumpAndSettle();
    pages.closeOld();
    await tester.pumpAndSettle();
    expect(left(), ['主畫面']);
  });

  testWidgets('回到被蓋住的頁面，不關掉它的面板，也不關掉在填的', (tester) async {
    await open(tester);
    final form = await push(tester, '表單', keep: yes);
    await panel(tester, '表單的面板');
    pages.reveal(form);
    await tester.pumpAndSettle();
    expect(left(), ['主畫面', '表單', '表單的面板']);

    await push(tester, '通知');
    await panel(tester, '通知的對話框');
    pages.reveal(form);
    await tester.pumpAndSettle();
    expect(left(), ['主畫面', '表單', '表單的面板']);

    await push(tester, '通知');
    await push(tester, '另一張', keep: yes);
    pages.reveal(form);
    await tester.pumpAndSettle();
    expect(left(), ['主畫面', '表單', '表單的面板', '通知', '另一張']);
  });

  testWidgets('App 有掛上，主畫面才找得到', (tester) async {
    mockPlugins(tester);
    await tester.pumpWidget(const AssetPilotApp());
    OpenPages? found() => tester
        .widget<MaterialApp>(find.byType(MaterialApp))
        .navigatorObservers!
        .whereType<OpenPages>()
        .firstOrNull;
    final first = found();
    expect(first, isNotNull);
    themeMode.value = ThemeMode.dark;
    addTearDown(() => themeMode.value = ThemeMode.system);
    await tester.pump();
    expect(found(), same(first), reason: '重建時不能換成空的');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });
}

Widget _content(String name, bool Function()? keep) => keep == null
    ? Text(name)
    : KeepOpen(when: keep, child: Text(name));
