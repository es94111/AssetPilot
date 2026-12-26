// 對帳結果：差多少、每一筆的處理、補記和復原，還有沒收到回應時不會變兩筆。
import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/screens/reconciliation/reconciliation_screen.dart';
import 'package:assetpilot/screens/reconciliation/result_screen.dart';
import 'package:assetpilot/screens/transaction_detail_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/steps.dart' hide Json, reply;
import 'fixture.dart';

const _create = 'POST /api/transactions';

void main() {
  late ReconcileServer server;
  late String id;

  /// 沒收到回應的紀錄在關掉 App 以前都留著，每個測試用不同的差異才不會互相影響。
  var round = 0;
  late String interest, phone;
  setUp(() {
    server = ReconcileServer()..start();
    round += 10;
    interest = idOf(round + 3);
    phone = idOf(round + 2);
    id = server.addSession(
      diffs: [
        for (final (index, one) in someDiffs().indexed)
          {...one, 'id': idOf(round + index + 1)},
      ],
    );
  });

  Future<void> open(WidgetTester tester) =>
      openPage(tester, ReconcileResultScreen(id: id));

  Finder row(String name) => find
      .ancestor(
        of: find.text(name),
        matching: find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == 'DiffRow',
        ),
      )
      .first;
  Finder inRow(String name, String label) =>
      find.descendant(of: row(name), matching: find.textContaining(label));

  Future<void> back(WidgetTester tester) async {
    Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
    await settle(tester);
  }

  /// 補記面板裡的「存好」。
  Future<void> save(WidgetTester tester) async {
    await press(tester, '存好');
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
  }

  /// 等提示消失。
  Future<void> calm(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 12));
    await settle(tester);
  }

  List<Json> added() => [
    for (final tx in server.transactions)
      if ('${tx['id']}'.startsWith('n')) tx,
  ];

  testWidgets('差額、每一組、期間以外的都在', (tester) async {
    await open(tester);
    expect(find.text('帳上比銀行多 875 元'), findsOneWidget);
    expect(find.text('玉山銀行 · 12/1–12/31 · 玉山銀行_202612.csv'), findsOneWidget);
    expect(find.text('處理了 0／4 筆'), findsOneWidget);
    expect(find.text('金額不一樣（1）'), findsOneWidget);
    expect(find.text('銀行有、帳上沒有（2）'), findsOneWidget);
    expect(find.text('帳上有、銀行沒有（1）'), findsOneWidget);
    expect(inRow('全聯福利中心 內湖店', '帳上寫「全聯買菜」 · 明細第 6 列'), findsOneWidget);
    expect(find.text('帳上多 80'), findsOneWidget);
    expect(find.text('跨年飲料'), findsNothing);
    await press(tester, '明細期間以外的 1 筆，不算差異');
    expect(find.text('跨年飲料'), findsOneWidget);
    expect(inRow('跨年飲料', '標示沒問題'), findsNothing);
    await press(tester, '對上了 21 筆');
    expect(has('明細有 24 筆，帳上同一段期間有 23 筆'), findsOneWidget);
  });

  testWidgets('補記一筆：記進帳上、差額跟著變，復原就刪掉', (tester) async {
    await open(tester);
    await press(tester, inRow('中華電信費', '補記這一筆'));
    expect(find.text('補記一筆支出'), findsOneWidget);
    // 以前記過同樣的說明，分類先照那樣填。
    await settle(tester);
    expect(find.text('12 月 12 日'), findsOneWidget);
    await save(tester);
    final tx = added().single;
    expect(tx['amount'], 1280);
    expect(tx['type'], 'expense');
    expect(tx['date'], '2026-12-12');
    expect(tx['note'], '中華電信費');
    expect(tx['accountId'], 'bank');
    expect(tx['categoryId'], 'phone');
    expect(inRow('中華電信費', '已補記'), findsOneWidget);
    expect(find.text('處理了 1／4 筆'), findsOneWidget);
    expect(find.text('帳上比銀行少 405 元'), findsOneWidget);

    await press(tester, '復原');
    expect(added(), isEmpty);
    expect(inRow('中華電信費', '補記這一筆'), findsOneWidget);
    expect(find.text('帳上比銀行多 875 元'), findsOneWidget);
    await calm(tester);
  });

  testWidgets('補記只能選子分類，伺服器不收整個大類', (tester) async {
    await open(tester);
    await press(tester, inRow('中華電信費', '補記這一筆'));
    await settle(tester);
    await press(tester, '分類');
    expect(find.textContaining('全部'), findsNothing);
  });

  testWidgets('其實記好了但沒收到回應：關掉再開、再按一次，還是一筆', (tester) async {
    server.lost.add(_create);
    await open(tester);
    await press(tester, inRow('利息', '補記這一筆'));
    await save(tester);
    expect(has('不確定有沒有存好。再按一次「存好」，不會記成兩筆。'), findsOneWidget);
    expect(added(), hasLength(1));
    await back(tester);
    // 那一列也寫著不確定，不說已補記。
    expect(inRow('利息', '上次沒收到回應'), findsOneWidget);
    expect(inRow('利息', '已補記'), findsNothing);
    expect(inRow('中華電信費', '上次沒收到回應'), findsNothing);

    await press(tester, inRow('利息', '補記這一筆').last);
    await save(tester);
    expect(added(), hasLength(1));
    expect(inRow('利息', '已補記'), findsOneWidget);
    for (final request in server.to('/api/transactions', 'POST')) {
      expect((jsonDecode(request.body) as Json)['clientRef'], interest);
    }
    await calm(tester);
  });

  testWidgets('沒收到回應後改了內容再存：同一筆改成新的，不會多一筆', (tester) async {
    server.lost.add(_create);
    await open(tester);
    await press(tester, inRow('利息', '補記這一筆'));
    await save(tester);
    await type(tester, '備註', '十二月利息');
    await save(tester);
    expect(added().single['note'], '十二月利息');
    expect(added().single['amount'], 35);
    expect(inRow('利息', '已補記'), findsOneWidget);
    await calm(tester);
  });

  testWidgets('一筆記好、一筆不確定、一筆還沒：每一列各自說清楚', (tester) async {
    await open(tester);
    await press(tester, inRow('中華電信費', '補記這一筆'));
    await save(tester);
    await calm(tester);
    server.refused[_create] = (504, {'error': 'gateway'});
    await press(tester, inRow('利息', '補記這一筆'));
    await save(tester);
    await back(tester);
    expect(inRow('中華電信費', '已補記'), findsOneWidget);
    expect(inRow('利息', '上次沒收到回應'), findsOneWidget);
    expect(find.text('處理了 1／4 筆'), findsOneWidget);
    expect(added(), hasLength(1));
    expect(phone, isNot(interest));
  });

  testWidgets('之前就補記過、後來改過內容：不再記，也不蓋掉', (tester) async {
    await open(tester);
    await press(tester, inRow('利息', '補記這一筆'));
    await save(tester);
    await calm(tester);
    added().single['note'] = '後來改的';
    await press(tester, inRow('利息', '取消標示'));
    await press(tester, inRow('利息', '補記這一筆'));
    await save(tester);
    expect(has('這一筆之前已經補記過，沒有再記一次'), findsOneWidget);
    expect(added().single['note'], '後來改的');
    expect(server.requests.where((r) => r.method == 'PUT'), isEmpty);
    // 不是這次記的，不能用復原刪掉。
    expect(find.text('復原'), findsNothing);
    await calm(tester);
  });

  testWidgets('以前補記過、內容一樣：不說剛記好，也不能用復原刪掉以前那筆', (tester) async {
    await open(tester);
    await press(tester, inRow('利息', '補記這一筆'));
    await save(tester);
    await calm(tester);
    await press(tester, inRow('利息', '取消標示'));
    await press(tester, inRow('利息', '補記這一筆'));
    await save(tester);
    expect(added(), hasLength(1));
    expect(has('這一筆之前已經補記過，沒有再記一次'), findsOneWidget);
    expect(find.text('復原'), findsNothing);
    expect(inRow('利息', '已補記'), findsOneWidget);
    await calm(tester);
  });

  testWidgets('離開再打開後才按復原，打開的那一頁跟著變回還沒補記', (tester) async {
    await openPage(tester, const ReconciliationScreen(accountId: 'bank'));
    await press(tester, '玉山銀行_202612.csv');
    await press(tester, inRow('利息', '補記這一筆'));
    await save(tester);
    await back(tester);
    await press(tester, '玉山銀行_202612.csv');
    expect(inRow('利息', '已補記'), findsOneWidget);
    await press(tester, '復原');
    expect(added(), isEmpty);
    expect(inRow('利息', '補記這一筆'), findsOneWidget);
    await calm(tester);
  });

  testWidgets('被拒絕：照伺服器的說明，內容留著，那一列還是沒補記', (tester) async {
    server.refused[_create] = (422, {'error': '這個帳戶不能用'});
    await open(tester);
    await press(tester, inRow('利息', '補記這一筆'));
    await type(tester, '備註', '我改過的');
    await save(tester);
    expect(has('這個帳戶不能用'), findsOneWidget);
    expect(find.text('我改過的'), findsOneWidget);
    await back(tester);
    expect(inRow('利息', '上次沒收到回應'), findsNothing);
    expect(added(), isEmpty);
  });

  testWidgets('存的時候鎖住面板，連按不會送兩次', (tester) async {
    server.slow[_create] = const Duration(seconds: 6);
    await open(tester);
    await press(tester, inRow('利息', '補記這一筆'));
    await press(tester, '存好');
    await tester.tapAt(const Offset(200, 5));
    await settle(tester);
    expect(find.text('補記一筆收入'), findsOneWidget);
    await tester.pump(const Duration(seconds: 8));
    await settle(tester);
    expect(server.to('/api/transactions', 'POST'), hasLength(1));
    expect(find.text('補記一筆收入'), findsNothing);
    await calm(tester);
  });

  testWidgets('離線補記：說還沒送出，不會存成別的東西', (tester) async {
    await open(tester);
    await press(tester, inRow('利息', '補記這一筆'));
    ConnectivityService.instance.isOnline.value = false;
    await save(tester);
    expect(has('現在沒有網路，還沒有送出。'), findsOneWidget);
    expect(server.to('/api/transactions', 'POST'), isEmpty);
    await back(tester);
    expect(inRow('利息', '上次沒收到回應'), findsNothing);
  });

  testWidgets('只有台幣、還在用的帳戶可以選', (tester) async {
    await open(tester);
    await press(tester, inRow('利息', '補記這一筆'));
    await press(tester, find.text('玉山銀行').last);
    expect(find.text('現金回饋卡'), findsOneWidget);
    expect(find.text('美元帳戶'), findsNothing);
    expect(find.text('舊信用卡'), findsNothing);
    await press(tester, '先不選帳戶');
    expect(has('沒有選帳戶的話，下次'), findsOneWidget);
    await save(tester);
    expect(added().single['accountId'], '');
    await calm(tester);
  });

  testWidgets('復原沒收到回應時再確認一次，真的刪掉才說已復原', (tester) async {
    await open(tester);
    await press(tester, inRow('利息', '補記這一筆'));
    await save(tester);
    server.lost.add('DELETE /api/transactions/${added().single['id']}');
    await press(tester, '復原');
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    expect(added(), isEmpty);
    expect(inRow('利息', '補記這一筆'), findsOneWidget);
    await calm(tester);
  });

  testWidgets('復原失敗：還是已補記，並說沒有復原', (tester) async {
    await open(tester);
    await press(tester, inRow('利息', '補記這一筆'));
    await save(tester);
    server.refused['DELETE /api/transactions/${added().single['id']}'] = (
      409,
      {'error': 'busy'},
    );
    await press(tester, '復原');
    expect(added(), hasLength(1));
    expect(inRow('利息', '已補記'), findsOneWidget);
    expect(find.text('已復原，這一筆還沒補記'), findsNothing);
    await calm(tester);
  });

  testWidgets('去改金額不同的那一筆，回來自動算處理好', (tester) async {
    await open(tester);
    await press(tester, inRow('全聯福利中心 內湖店', '去改這一筆'));
    expect(find.byType(TransactionDetailScreen), findsOneWidget);
    server.tx('t1')['amount'] = 320;
    await back(tester);
    expect(inRow('全聯福利中心 內湖店', '帳上已經改好'), findsOneWidget);
    expect(find.text('帳上比銀行多 795 元'), findsOneWidget);
  });

  testWidgets('去看了但沒改，不會自己標示', (tester) async {
    await open(tester);
    await press(tester, inRow('全聯福利中心 內湖店', '去改這一筆'));
    await back(tester);
    expect(inRow('全聯福利中心 內湖店', '去改這一筆'), findsOneWidget);
    expect(find.text('處理了 0／4 筆'), findsOneWidget);
  });

  testWidgets('帳上那一筆已經刪掉：說明，並算處理好', (tester) async {
    server.transactions.removeWhere((tx) => tx['id'] == 't2');
    await open(tester);
    await press(tester, inRow('朋友聚餐', '看這一筆'));
    await settle(tester);
    expect(find.byType(TransactionDetailScreen), findsNothing);
    expect(inRow('朋友聚餐', '帳上已經改好'), findsOneWidget);
    await calm(tester);
  });

  testWidgets('全部處理完才能完成；關掉再開還記得，歷次對帳寫已完成', (tester) async {
    await open(tester);
    expect(find.text('完成對帳'), findsNothing);
    for (final name in ['全聯福利中心 內湖店', '中華電信費', '利息', '朋友聚餐']) {
      await press(tester, inRow(name, '標示沒問題'));
    }
    expect(find.text('其中 4 筆你看過，標示沒問題。'), findsOneWidget);
    // 標示不會改帳，差多少還是多少。
    expect(find.text('帳上比銀行多 875 元'), findsOneWidget);
    await press(tester, '完成對帳');
    expect(find.text('這一期對完了'), findsOneWidget);
    await calm(tester);

    await openPage(tester, const ReconciliationScreen(accountId: 'bank'));
    expect(find.text('已完成'), findsOneWidget);
    await press(tester, '玉山銀行_202612.csv');
    expect(find.text('這一期對完了'), findsOneWidget);
    await press(tester, inRow('利息', '取消標示'));
    expect(find.text('處理了 3／4 筆'), findsOneWidget);
    await back(tester);
    expect(find.text('5 筆差異'), findsOneWidget);
  });

  testWidgets('找不到這一次時說明，不是一直轉', (tester) async {
    await openPage(tester, const ReconcileResultScreen(id: 'gone'));
    expect(has('找不到這次對帳'), findsOneWidget);
  });

  testWidgets('讀不到可以重試；讀過的留在畫面上', (tester) async {
    server.down = true;
    await open(tester);
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(find.text('再試一次'), findsOneWidget);
    server.down = false;
    await press(tester, '再試一次');
    expect(find.text('帳上比銀行多 875 元'), findsOneWidget);
  });

  testWidgets('補記面板開著時換帳本，不會記到新的帳本', (tester) async {
    await open(tester);
    await press(tester, inRow('利息', '補記這一筆'));
    await tester.runAsync(() => ApiClient.instance.setActiveLedgerId('other'));
    await settle(tester);
    if (find.text('存好').evaluate().isNotEmpty) await save(tester);
    expect(server.to('/api/transactions', 'POST'), isEmpty);
    expect(added(), isEmpty);
  });

  testWidgets('隱藏金額時，畫面和報讀都沒有數字', (tester) async {
    await tester.runAsync(() => setAmountsHidden(true));
    final semantics = tester.ensureSemantics();
    await open(tester);
    await press(tester, inRow('中華電信費', '補記這一筆'));
    for (final number in ['875', '1,280', '320', '240', '450']) {
      expect(has(number), findsNothing);
      expect(find.bySemanticsLabel(RegExp(number)), findsNothing);
    }
    await save(tester);
    expect(has('1,280'), findsNothing);
    await calm(tester);
    semantics.dispose();
  });

  testWidgets('每一顆按鈕都報得出是哪一筆，也都按得到', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    for (final label in [
      '補記這一筆：利息',
      '標示沒問題：利息',
      '去改這一筆：全聯福利中心 內湖店',
      '看這一筆：朋友聚餐',
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget);
    }
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    tester.semantics.tap(find.semantics.byLabel('標示沒問題：利息'));
    await settle(tester);
    expect(find.bySemanticsLabel('取消標示：利息'), findsOneWidget);
    await openPage(tester, const ReconciliationScreen(accountId: 'bank'));
    pickNext('a.csv', statementCsv);
    await press(tester, '選擇檔案');
    await press(tester, '檔案格式');
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });
}
