// 離線草稿：看得出哪幾筆沒送出、為什麼，改好再送時不能記成兩筆。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/offline/form_draft_store.dart';
import 'package:assetpilot/offline/offline_draft_core.dart';
import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/screens/drafts/draft_edit_screen.dart';
import 'package:assetpilot/screens/offline_drafts_screen.dart';
import 'package:assetpilot/ui/preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../add/add_harness.dart';
import 'drafts_fixture.dart';

void main() {
  setUpAdd();
  setUpDrafts();
  late DraftApi api;
  late FakeServer server;

  setUp(() {
    api = OfflineDraftService.overrideApi = DraftApi();
    OfflineDraftService.overrideSendContext = DraftContext();
    server = FakeServer();
  });

  Future<void> open(WidgetTester tester, List<OfflineDraft> drafts) async {
    ApiClient.testClientFactory = server.client;
    tester.view
      ..physicalSize = const Size(412, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await putDrafts(drafts);
    await tester.pumpWidget(const MaterialApp(home: OfflineDraftsScreen()));
    await tester.pumpAndSettle();
  }

  Future<List<OfflineDraft>> left() => OfflineDraftService.instance.list();

  /// 提示要等幾秒才會收起來，測試結束前讓它跑完。
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  }

  testWidgets('沒有送成功的排在最前面，原因看得懂，不出現網址和狀態碼', (tester) async {
    await open(tester, mixedDrafts());
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('沒有送成功（2）'), lessThan(top('等你送出（3）')));
    expect(top('等你送出（3）'), lessThan(top('只差照片（1）')));
    expect(find.text('信用卡已停用，請選擇其他帳戶'), findsOneWidget);
    expect(find.text('伺服器暫時沒有回應，過一會兒再試一次。'), findsOneWidget);
    expect(find.text('照片沒有傳上去。'), findsOneWidget);
    expect(find.textContaining('連不上伺服器，不確定有沒有送到'), findsOneWidget);
    expect(find.text('薪轉戶 → 行動支付'), findsOneWidget);
    expect(find.textContaining('asset.shao.one'), findsNothing);
    expect(find.textContaining('HTTP'), findsNothing);
    await finish(tester);
  });

  testWidgets('打開頁面不會自己送出，按送出才會', (tester) async {
    await open(tester, [draftOf(1)]);
    expect(api.created, isEmpty);
    await tester.tap(find.text('送出'));
    await tester.pumpAndSettle();
    expect(api.created.single['clientRef'], refOf(1));
    expect(find.text('已入帳'), findsOneWidget);
    expect(find.text('目前沒有離線草稿。'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('沒有網路時按送出只說明，不會用掉重試次數', (tester) async {
    ConnectivityService.instance.isOnline.value = false;
    await open(tester, [draftOf(1)]);
    await tester.tap(find.text('送出'));
    await tester.pumpAndSettle();
    expect(api.created, isEmpty);
    expect((await left()).single.attempts, 0);
    await finish(tester);
  });

  testWidgets('二十筆全部送出：先說幾筆，途中斷線就停下來，說剩幾筆', (tester) async {
    api.answer = (_) => api.created.length > 6
        ? ApiException(0, '無法連線到後端（https://x）：timeout')
        : null;
    await open(tester, [
      ...twentyDrafts(),
      draftOf(
        30,
        status: OfflineDraftStatus.failed,
        attempts: 1,
        error: '分類不存在',
      ),
    ]);
    await tester.tap(find.text('全部送出'));
    await tester.pumpAndSettle();
    expect(find.textContaining('將送出 20 筆'), findsOneWidget);
    expect(find.textContaining('沒有送成功的 1 筆不會一起送'), findsOneWidget);
    await tester.tap(find.text('全部送出').last);
    await tester.pumpAndSettle();
    expect(api.created, hasLength(7));
    expect(find.text('已入帳 6 筆\n還有 14 筆沒有送出'), findsOneWidget);
    expect(await left(), hasLength(15));
    OfflineDraftService.instance.pause();
    await finish(tester);
  });

  testWidgets('刪除前說清楚是哪一筆、多少錢；隱藏金額時不寫出來', (tester) async {
    await open(tester, [mixedDrafts()[1]]);
    await tester.tap(find.text('刪除'));
    await tester.pumpAndSettle();
    expect(find.textContaining(r'百貨公司週年慶買的外套和圍巾 · NT$1,280'), findsOneWidget);
    expect(find.textContaining('刪除後不能復原'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await left(), hasLength(1));

    await setAmountsHidden(true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('刪除'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1,280'), findsNothing);
    await tester.tap(find.text('刪除').last);
    await tester.pumpAndSettle();
    expect(await left(), isEmpty);
    expect(find.text('已刪除，沒有記到帳本'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('只能看的帳本：說明原因，不放送出和修改', (tester) async {
    await ApiClient.instance.setActiveLedgerId('', readOnly: true);
    await open(tester, mixedDrafts());
    expect(find.textContaining('你在這本帳本只能看'), findsOneWidget);
    for (final text in ['全部送出', '再試一次', '改好再送', '補傳照片']) {
      expect(find.text(text), findsNothing, reason: text);
    }
    expect(find.text('刪除'), findsNWidgets(2));
    await finish(tester);
  });

  group('改好再送', () {
    testWidgets('分類已經刪掉：標出要補的地方，補好送出後草稿消失，另一筆沒存的還在', (tester) async {
      await keepUnfinished({'type': 'expense', 'note': '另一筆'});
      await open(tester, [
        draftOf(
          1,
          payload: {'categoryId': '不見了'},
          status: OfflineDraftStatus.failed,
          attempts: 1,
          error: '分類不存在',
        ),
      ]);
      await tester.tap(find.text('改好再送'));
      await tester.pumpAndSettle();
      expect(shownAmount(tester), '120');
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(server.calls, isEmpty);
      await choose(tester, '咖啡');
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      final body = server.sent('POST /api/transactions').single;
      expect(body['clientRef'], refOf(1));
      expect(body['categoryId'], '咖啡');
      expect(body['note'], '山上的咖啡店');
      expect(find.byType(DraftEditScreen), findsNothing);
      expect(await left(), isEmpty);
      expect((await FormDraftStore.load('u', ''))?['note'], '另一筆');
      await finish(tester);
    });

    testWidgets('上次其實已經記好：改用新的金額更新，不會變兩筆', (tester) async {
      server.on = (method, path, body) =>
          method == 'POST' && path == '/api/transactions'
          ? reply({'id': 'there', 'inserted': false})
          : null;
      await open(tester, [draftOf(1, attempts: 2, error: '無法連線到後端（x）')]);
      await tester.tap(find.text('山上的咖啡店'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('修改'));
      await tester.pumpAndSettle();
      await press(tester, '+30');
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(server.calls, [
        'POST /api/transactions',
        'PUT /api/transactions/there',
      ]);
      expect(server.bodies.last['amount'], 150);
      expect(await left(), isEmpty);
      await finish(tester);
    });

    testWidgets('轉帳改過：先拿掉可能已經記好的那一筆，再記新的', (tester) async {
      await open(tester, [
        draftOf(
          1,
          kind: OfflineDraftKind.transfer,
          attempts: 1,
          error: '無法連線到後端（x）',
        ),
      ]);
      await tester.tap(find.text('薪轉戶 → 行動支付'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('修改'));
      await tester.pumpAndSettle();
      await press(tester, '+500');
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(server.calls, [
        'POST /api/transactions/transfer',
        'DELETE /api/transactions/out-1',
        'POST /api/transactions/transfer',
      ]);
      final sent = server.sent('POST /api/transactions/transfer');
      expect([for (final body in sent) body['amount']], [3000, 3500]);
      expect(sent.first['clientRef'], refOf(1));
      expect(sent.last['clientRef'], isNot(refOf(1)));
      expect(await left(), isEmpty);
      await finish(tester);
    });

    testWidgets('沒有網路：改好先存著，還是同一筆，照片也在', (tester) async {
      await open(tester, [
        draftOf(1, photos: ['a.enc']),
      ]);
      await tester.tap(find.text('山上的咖啡店'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('修改'));
      await tester.pumpAndSettle();
      ConnectivityService.instance.isOnline.value = false;
      await tester.pumpAndSettle();
      expect(find.text('1 張照片會一起送出'), findsOneWidget);
      await press(tester, '+30');
      await tester.tap(find.text('先存著'));
      await tester.pumpAndSettle();
      expect(server.calls, isEmpty);
      final draft = (await left()).single;
      expect(draft.clientRef, refOf(1));
      expect(draft.payload['amount'], 150);
      expect(draft.photoPaths, ['a.enc']);
      await finish(tester);
    });

    testWidgets('伺服器還是不收：留在畫面上，說原因，草稿沒有不見', (tester) async {
      server.on = (method, path, body) =>
          method == 'POST' ? reply({'error': '帳戶不存在'}, 400) : null;
      await open(tester, [
        draftOf(1, status: OfflineDraftStatus.failed, attempts: 1, error: 'x'),
      ]);
      await tester.tap(find.text('改好再送'));
      await tester.pumpAndSettle();
      await press(tester, '+30');
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(find.text('帳戶不存在'), findsOneWidget);
      await tester.tap(find.byTooltip('關閉').first);
      await tester.pumpAndSettle();
      expect(find.text('放棄這次的修改？'), findsOneWidget);
      await tester.tap(find.text('放棄修改'));
      await tester.pumpAndSettle();
      expect((await left()).single.payload['amount'], 120);
      await finish(tester);
    });

    testWidgets('有照片：交易只記一次，照片沒傳成功時說清楚並留下來', (tester) async {
      api.uploadError = ApiException(503, '忙碌');
      await open(tester, [
        draftOf(
          1,
          status: OfflineDraftStatus.failed,
          attempts: 1,
          error: '分類不存在',
          photos: ['a.enc'],
        ),
      ]);
      await tester.tap(find.text('改好再送'));
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      expect(server.calls, ['POST /api/transactions']);
      expect(api.created, isEmpty);
      final draft = (await left()).single;
      expect(draft.postedTransactionId, 'new-1');
      expect(find.text('只差照片（1）'), findsOneWidget);
      expect(find.text('已入帳\n另有 1 張照片待補上傳'), findsOneWidget);
      await finish(tester);
    });
  });
}
