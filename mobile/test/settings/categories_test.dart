// 分類：筆數、搜尋、新增修改、排序、刪除前先把交易改到別的分類。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/categories/category_model.dart';
import 'package:assetpilot/screens/categories_screen.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'steps.dart';

void main() {
  late SettingsServer server;
  setUp(() async {
    server = SettingsServer();
    await server.install();
    await ApiClient.instance.setActiveLedgerId(personalLedger);
  });

  Future<void> open(WidgetTester tester) =>
      openPage(tester, const CategoriesScreen());

  test('分組、搜尋、筆數、選色和網頁相同', () {
    final all = [
      for (final row in demoCategories()) Category.fromJson(row),
      Category.fromJson(category('lost', '孤兒', parent: 'deleted')),
    ];
    final groups = groupCategories(all, 'expense');
    expect(groups.last.parent.id, 'lost', reason: '父分類不見的也要看得到');
    expect(searchGroups(groups, '交通').single.children, hasLength(3));
    expect(searchGroups(groups, '計程').single.children.single.name, '計程車');
    expect(usedThisYear(all, groups.first.parent), 2 + 257 + 171 + 160);
    expect(
      usedThisYear([
        Category.fromJson({'id': 'x'}),
      ], groups[1].parent),
      0,
    );
    expect(
      usedThisYear([], Category.fromJson({'id': 'x', 'name': '舊的伺服器'})),
      isNull,
    );
    expect(
      moveTargets(all, groups.first.parent).any((c) => c.id == 'lunch'),
      isFalse,
    );
    expect(swatches, hasLength(10));
    expect(swatchKind(autoColor), SwatchKind.auto);
    expect(swatchKind(''), SwatchKind.auto);
    expect(swatchKind(greyColor), SwatchKind.grey);
    expect(swatchKind(swatches[3].toUpperCase()), SwatchKind.listed);
    expect(swatchKind('#123456'), SwatchKind.custom);
    expect(moved(['a', 'b', 'c'], 2, 0), ['c', 'a', 'b']);
  });

  testWidgets('筆數、切換收入、搜尋；舊的伺服器不顯示筆數', (tester) async {
    await open(tester);
    expect(
      server.to('GET /api/categories').single.url.queryParameters['usage'],
      '1',
    );
    expect(find.text('590 筆'), findsOneWidget);
    expect(find.text('月薪'), findsNothing);
    await tester.enterText(find.byType(TextField), '計程');
    await tester.pump();
    expect(find.text('計程車'), findsOneWidget);
    expect(find.text('停車費'), findsNothing);
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();
    await press(tester, '清除搜尋');
    expect(find.text('停車費'), findsOneWidget);
    await press(tester, '收入');
    expect(find.text('月薪'), findsOneWidget);
    expect(find.byType(TextField), findsNothing, reason: '沒幾個就不用搜尋');

    server.old = true;
    await open(tester);
    expect(find.text('午餐'), findsOneWidget);
    expect(has(' 筆'), findsNothing);
    expect(find.text('今年用了幾筆'), findsNothing);
  });

  testWidgets('檢視者沒有新增與排序，點了看今年的交易', (tester) async {
    await ApiClient.instance.setActiveLedgerId('club', readOnly: true);
    await open(tester);
    expect(find.byTooltip('新增分類'), findsNothing);
    expect(find.text('調整順序'), findsNothing);
    await press(tester, '午餐');
    final page = tester.widget<TransactionsScreen>(
      find.byType(TransactionsScreen),
    );
    expect(page.initialFilter?.categoryId, 'lunch');
    expect(page.initialFilter?.from, DateTime(2026));
    expect(server.writes, isEmpty);
  });

  testWidgets('新增：同名擋下，沒收到回應也不會變兩個', (tester) async {
    await open(tester);
    await press(tester, find.byTooltip('新增分類'));
    await press(tester, '存好');
    expect(find.text('請輸入名稱'), findsOneWidget);
    await type(tester, '名稱', '餐飲');
    await press(tester, '存好');
    expect(find.text('已經有「餐飲」了，換一個名稱'), findsOneWidget);
    await type(tester, '名稱', '寵物');
    await press(tester, find.bySemanticsLabel('莓紅色'));
    server.lost.add('POST /api/categories');
    await press(tester, '存好');
    expect(server.sent('POST /api/categories').single, {
      'name': '寵物',
      'type': 'expense',
      'color': swatches[2],
      'parentId': '',
    });
    expect(find.text('已新增「寵物」'), findsOneWidget);
    expect(find.text('寵物'), findsOneWidget);
  });

  testWidgets('修改：用過的不能換收支，別處刪掉了會說', (tester) async {
    await open(tester);
    await press(tester, '午餐');
    expect(find.text('今年 257 筆，全部 612 筆'), findsOneWidget);
    expect(find.text('收入'), findsNothing);
    await type(tester, '名稱', '中餐');
    await press(tester, '存好修改');
    expect(server.sent('PUT /api/categories/lunch').single, {
      'name': '中餐',
      'type': 'expense',
      'color': '#94a3b8',
      'parentId': 'food',
    });
    expect(find.text('已改好「中餐」'), findsOneWidget);

    // 沒存過顏色的，改名時不會變成灰色。
    server.categories.firstWhere((c) => c['id'] == 'wear')['color'] = null;
    await open(tester);
    await press(tester, '服飾');
    await type(tester, '名稱', '衣服');
    await press(tester, '存好修改');
    expect(server.sent('PUT /api/categories/wear').single['color'], autoColor);

    await press(tester, '停車費');
    expect(find.text('還沒有交易用到'), findsOneWidget);
    expect(find.text('收入'), findsOneWidget);
    await type(tester, '名稱', '停車');
    server.categories.removeWhere((c) => c['id'] == 'parking');
    await press(tester, '存好修改');
    expect(find.text('這個分類已經被刪掉了'), findsOneWidget);
  });

  testWidgets('從父分類新增子分類', (tester) async {
    await open(tester);
    await press(tester, '交通');
    expect(has('底下有子分類'), findsOneWidget);
    await press(tester, '新增子分類');
    await type(tester, '名稱', '共享單車');
    await press(tester, '存好');
    expect(server.sent('POST /api/categories').single['parentId'], 'move');
  });

  testWidgets('排序不必拖曳，一起存', (tester) async {
    await open(tester);
    await press(tester, '調整順序');
    expect(enabled(tester, '存好'), isFalse);
    await press(tester, find.byTooltip('把「其他」移到最上面'));
    await press(tester, find.byTooltip('把「餐飲」往下移'));
    await press(tester, '最上層的分類');
    await press(tester, '「交通」底下');
    await press(tester, find.byTooltip('把「停車費」往上移'));
    await press(tester, '存好');
    final sent = server.sent('POST /api/categories/reorder');
    expect(sent.map((b) => b['scope']), ['parents:expense', 'children:move']);
    List<Object?> ids(Json body) => [
      for (final item in body['items'] as List) item['id'],
    ];
    expect(ids(sent[0]).take(3), ['other', 'move', 'food']);
    expect(ids(sent[1]), ['bus', 'parking', 'taxi']);
    expect((sent[0]['items'] as List).first['sortOrder'], 1);
    expect(find.text('順序存好了'), findsOneWidget);
  });

  testWidgets('刪除：先改到別的分類，附上看到的版本', (tester) async {
    server.rules = [
      {'categoryId': 'taxi', 'note': '上班計程車', 'isActive': true},
    ];
    await open(tester);
    await press(tester, '計程車');
    await press(tester, find.byTooltip('刪除'));
    expect(has('有 3 筆交易用到「計程車」'), findsOneWidget);
    expect(has('固定收支「上班計程車」'), findsOneWidget);
    await press(tester, '改好並刪除');
    expect(find.text('先選要改到哪個分類'), findsOneWidget);
    expect(server.writes, isEmpty);
    await press(tester, '請選擇');
    await press(tester, find.text('大眾運輸').last);

    // 別人剛改過：整批不做，分類也不刪。
    server.refused['POST /api/transactions/batch-update'] = (
      409,
      {'error': '有交易已被修改'},
    );
    await press(tester, '改好並刪除');
    expect(has('有交易剛被別人改過'), findsOneWidget);
    expect(server.to('DELETE /api/categories/taxi'), isEmpty);

    await press(tester, '再試一次');
    final body = server.sent('POST /api/transactions/batch-update').last;
    expect(body['ids'], ['t0', 't1', 't2']);
    expect(body['expected_updated_at'], {'t0': 500, 't1': 501, 't2': 502});
    expect(body['patch'] ?? body['fields'], {'categoryId': 'bus'});
    expect(server.to('DELETE /api/categories/taxi'), hasLength(1));
    expect(find.text('已刪除「計程車」'), findsOneWidget);
    expect(find.text('計程車'), findsNothing);
  });

  testWidgets('刪除：讀不到筆數就先不刪；沒有交易的直接刪', (tester) async {
    server.broken.add('/api/transactions');
    await open(tester);
    await press(tester, '停車費');
    await press(tester, find.byTooltip('刪除'));
    expect(has('讀不到這個分類有幾筆交易'), findsOneWidget);
    expect(find.text('刪除'), findsNothing);
    server.broken.clear();
    await press(tester, '再試一次');
    expect(has('沒有交易用到它'), findsOneWidget);
    server.lost.add('DELETE /api/categories/parking');
    await press(tester, '刪除');
    expect(has('不確定做到哪裡'), findsOneWidget);
    await press(tester, '再試一次');
    expect(find.text('已刪除「停車費」'), findsOneWidget);
  });

  testWidgets('一個都沒有時可以加回預設', (tester) async {
    server.categories = [];
    await open(tester);
    await press(tester, '加回預設分類');
    expect(find.text('加回了 18 個分類'), findsOneWidget);
    expect(find.text('午餐'), findsOneWidget);
  });
}
