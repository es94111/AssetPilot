// 檔案格式：自動判斷不對時自己選，存起來下次自動用，也可以刪掉。
import 'dart:convert';

import 'package:assetpilot/screens/reconciliation/reconciliation_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/steps.dart' hide Json, reply;
import 'fixture.dart';

const _noHeader = '2026/12/01,早餐,-65\n2026/12/02,午餐,-120\n';
const _page = ReconciliationScreen(accountId: 'bank');

void main() {
  late ReconcileServer server;
  setUp(() => server = ReconcileServer()..start());

  Future<void> choose(
    WidgetTester tester,
    String text, [
    String button = '選擇檔案',
  ]) async {
    pickNext('明細.csv', text);
    await press(tester, button);
  }

  Future<void> select<T>(
    WidgetTester tester,
    String label,
    String option,
  ) async {
    await press(
      tester,
      find.descendant(
        of: find.ancestor(
          of: find.text(label),
          matching: find.byType(ApSelect<T>),
        ),
        matching: find.byType(InkWell),
      ),
    );
    await press(tester, option);
  }

  /// 欄位現在選的是什麼。
  Finder shows(String label, String value) => find.descendant(
    of: find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((w) => w is ApSelect),
    ),
    matching: find.text(value),
  );

  testWidgets('認不出金額欄時打開格式，選好就讀得到，金額只留一種', (tester) async {
    await openPage(tester, _page);
    await choose(tester, _noHeader);
    expect(find.text('還不知道哪一欄是金額，請選一欄。'), findsOneWidget);
    expect(enabled(tester, '開始比對'), isFalse);
    expect(enabled(tester, '存好格式'), isFalse);
    await select<String>(tester, '支出金額欄', '第 3 欄');
    await select<String>(tester, '金額欄', '第 3 欄');
    expect(shows('支出金額欄', '沒有'), findsOneWidget);
    expect(find.text('讀到 2 筆'), findsOneWidget);
    expect(find.text('−120'), findsOneWidget);
    await select<bool>(tester, '金額欄的正負', '正的是消費（信用卡）');
    expect(find.text('+120'), findsOneWidget);
  });

  testWidgets('標題前面的列數：清空時不會跳字，改了馬上重讀', (tester) async {
    await openPage(tester, _page);
    await choose(tester, statementCsv);
    await press(tester, '檔案格式');
    final field = find.descendant(
      of: find.ancestor(
        of: find.text('標題前面有幾列說明'),
        matching: find.byType(ApField),
      ),
      matching: find.byType(TextField),
    );
    String now() => tester.widget<TextField>(field).controller!.text;
    expect(now(), '2');
    await type(tester, '標題前面有幾列說明', '');
    await settle(tester);
    expect(now(), '');
    await type(tester, '標題前面有幾列說明', '2');
    await settle(tester);
    await select<String>(tester, '日期欄', '交易日期');
    expect(now(), '2');
  });

  testWidgets('存起來、下次自動用、刪除先問', (tester) async {
    await openPage(tester, _page);
    await choose(tester, _noHeader);
    await select<String>(tester, '金額欄', '第 3 欄');
    await press(tester, '存好格式');
    expect(find.text('先幫這個格式取個名字。'), findsOneWidget);
    await type(tester, '把這個格式存起來', '我的銀行');
    await press(tester, '存好格式');
    expect(server.formats.single['name'], '我的銀行');
    expect(find.text('用了「我的銀行」'), findsOneWidget);

    await openPage(tester, _page);
    await choose(tester, _noHeader);
    expect(find.text('讀到 2 筆'), findsOneWidget);
    expect(find.text('用了「我的銀行」'), findsOneWidget);
    await press(tester, '檔案格式');
    await press(tester, '刪除這個格式');
    expect(find.text('刪除格式「我的銀行」？'), findsOneWidget);
    expect(server.formats, hasLength(1));
    await press(tester, '刪除');
    expect(server.formats, isEmpty);
    expect(has('用了「'), findsNothing);
    // 已經選好的欄位還在。
    expect(find.text('讀到 2 筆'), findsOneWidget);
  });

  testWidgets('存格式沒收到回應：說不確定，名字留著，清單重讀', (tester) async {
    server.lost.add('POST /api/reconciliation/profiles');
    await openPage(tester, _page);
    await choose(tester, statementCsv);
    await press(tester, '檔案格式');
    await type(tester, '把這個格式存起來', '玉山');
    await press(tester, '存好格式');
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    expect(has('不確定有沒有存好。看一下「存好的格式」'), findsOneWidget);
    expect(find.text('玉山'), findsOneWidget);
    expect(find.text('存好的格式'), findsOneWidget);
    expect(server.formats, hasLength(1));
  });

  testWidgets('存好的格式讀不到，還是可以自己選欄位', (tester) async {
    server.broken.add('/api/reconciliation/profiles');
    await openPage(tester, _page);
    await tester.pump(const Duration(seconds: 3));
    await choose(tester, statementCsv);
    await press(tester, '檔案格式');
    expect(find.text('存好的格式讀不到，仍然可以自己選欄位。'), findsOneWidget);
    expect(find.text('讀到 3 筆'), findsOneWidget);
  });

  testWidgets('存的內容和網頁同一種寫法，網頁存的這裡也能用', (tester) async {
    await openPage(tester, _page);
    await choose(tester, statementCsv);
    await press(tester, '檔案格式');
    await type(tester, '把這個格式存起來', '玉山');
    await press(tester, '存好格式');
    final body = jsonDecode(
      server.to('/api/reconciliation/profiles', 'POST').single.body,
    ) as Json;
    final profile = body['profile'] as Json;
    expect(profile['delimiter'], ',');
    expect(profile['hasHeader'], true);
    expect(profile['dateFormat'], isA<String>());
    expect((profile['columns'] as Map)['date'], '交易日期');
    expect((profile['columns'] as Map)['debit'], '支出金額');
    expect((profile['columns'] as Map)['credit'], '存入金額');
  });
}
