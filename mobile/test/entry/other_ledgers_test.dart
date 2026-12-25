// 其他帳本的草稿：看得到、說得出是哪一本；帳本不在了也能改記或刪除。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/offline/draft_groups.dart';
import 'package:assetpilot/offline/offline_draft_core.dart';
import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/offline/offline_draft_store.dart';
import 'package:assetpilot/screens/drafts/draft_edit_screen.dart';
import 'package:assetpilot/screens/offline_drafts_screen.dart';
import 'package:assetpilot/screens/transactions/tx_drafts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../add/add_harness.dart';
import 'drafts_fixture.dart';
import 'more_fixture.dart' show morePage;

void main() {
  setUpAdd();
  setUpDrafts();
  final service = OfflineDraftService.instance;
  final api = ApiClient.instance;
  late FakeServer server;
  late List<Map<String, Object>> ledgers;

  setUp(() {
    ledgers = [
      {'id': 'personal:u', 'name': 'Personal', 'isPersonal': true},
      {'id': 'home', 'name': '我們家', 'role': 'editor', 'isShared': true},
      {'id': 'trip', 'name': '環島', 'role': 'viewer', 'isShared': true},
    ];
    server = FakeServer(
      on: (method, path, _) => path == '/api/ledgers' ? reply(ledgers) : null,
    );
  });

  Future<void> start(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'authCookie': 'authToken=t'});
    await tester.runAsync(api.init);
    ApiClient.testClientFactory = server.client;
    addTearDown(api.logout);
    await api.ledgers();
  }

  Future<void> put(String ledgerId, List<OfflineDraft> drafts) =>
      OfflineDraftStore.save('u', ledgerId, [
        for (final draft in drafts)
          OfflineDraft.fromJson({...draft.toJson(), 'ledgerId': ledgerId})!,
      ]);

  Future<void> open(WidgetTester tester, [Widget? page]) async {
    tester.view
      ..physicalSize = const Size(412, 2000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await service.refreshCount();
    await tester.pumpWidget(
      MaterialApp(home: page ?? const OfflineDraftsScreen()),
    );
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('目前這本在最前面，其他的依帳本分組，切過去就能送', (tester) async {
    await start(tester);
    await put('', [draftOf(1)]);
    await put('home', [
      draftOf(2, payload: {'note': '全聯'}),
      draftOf(3, payload: {'note': '瓦斯'}),
    ]);
    await put('trip', [
      draftOf(4, payload: {'note': '民宿'}),
    ]);
    await open(tester);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('個人帳本（目前使用）'), lessThan(top('山上的咖啡店')));
    expect(top('山上的咖啡店'), lessThan(top('我們家（2）')));
    expect(top('我們家（2）'), lessThan(top('全聯')));
    expect(find.text('環島（1）'), findsOneWidget);
    expect(find.textContaining('只能看，所以這些帳送不出去'), findsOneWidget);
    expect(find.text('送出'), findsOneWidget, reason: '只送目前這本的');

    await tap(tester, find.text('全聯'));
    expect(find.text('修改'), findsNothing);
    await tap(tester, find.text('切到這本帳本').last);
    expect(api.activeLedgerId, 'home');
    expect(find.text('我們家（目前使用）'), findsOneWidget);
    expect(find.text('全部送出'), findsOneWidget);
    expect(find.text('個人帳本（1）'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('帳本不在了：說清楚，整組改記到個人帳本，選好之前不能送', (tester) async {
    await start(tester);
    await put('home', [
      draftOf(
        2,
        payload: {
          'note': '全聯',
          'tagIds': ['t1'],
        },
        attempts: 2,
      ),
      draftOf(3, kind: OfflineDraftKind.transfer),
      draftOf(4, payload: {'note': '只差照片'}, posted: 'x', photos: ['a.enc']),
    ]);
    ledgers.removeWhere((ledger) => ledger['id'] == 'home');
    await open(tester);
    expect(find.text('我們家（3）'), findsOneWidget, reason: '名稱要記得');
    expect(find.textContaining('已經刪除，或你不再是成員'), findsOneWidget);
    expect(find.text('切到這本帳本'), findsNothing);

    await tap(tester, find.text('全部改記到個人帳本'));
    expect(find.text('把 2 筆改記到個人帳本？'), findsOneWidget);
    await tap(tester, find.text('改記到個人帳本').last);
    final groups = await service.groups();
    final moved = groups.first.drafts;
    expect(groups.first.personal, isTrue);
    expect(moved, hasLength(2));
    for (final draft in moved) {
      expect(draft.needsChoice, isTrue);
      expect(draft.ledgerId, '');
      expect(draft.sentPayload, isNull);
      expect([refOf(2), refOf(3)], isNot(contains(draft.clientRef)));
      expect(
        draft.payload.keys.toSet().intersection({
          'accountId',
          'categoryId',
          'fromAccountId',
          'toAccountId',
          'tagIds', //
        }),
        isEmpty,
      );
    }
    expect(moved.first.payload['amount'], 120);
    // 已經入帳、只差照片的，不能再記一次。
    expect(groups.last.drafts.single.postedTransactionId, 'x');
    expect(find.textContaining('選好帳戶與分類才能送出'), findsNWidgets(2));
    expect(find.text('再試一次'), findsNothing);
    final result = await service.submit(moved.first);
    expect(result.isSynced, isFalse);
    expect(server.calls, isEmpty);
    await finish(tester);
  });

  testWidgets('單筆改記：直接打開來選帳戶與分類，選好就送到個人帳本', (tester) async {
    await start(tester);
    await put('home', [
      draftOf(2, payload: {'note': '全聯'}),
    ]);
    ledgers.removeWhere((ledger) => ledger['id'] == 'home');
    await open(tester);
    await tap(tester, find.text('全聯'));
    await tap(tester, find.text('改記到個人帳本').last);
    expect(find.byType(DraftEditScreen), findsOneWidget);
    await tap(tester, find.text('午餐').last);
    await tap(tester, find.byKey(const ValueKey('add-account')));
    await tap(tester, find.text('薪轉戶').last);
    await tap(tester, find.text('送出').last);
    final body = server.sent('POST /api/transactions').single;
    expect(body['categoryId'], '午餐');
    expect(body['accountId'], '薪轉戶');
    expect(body['amount'], 120);
    expect(body['clientRef'], isNot(refOf(2)));
    expect(service.pendingCount.value, 0);
    await finish(tester);
  });

  testWidgets('整組刪除前寫出幾筆、多少錢；取消就都留著', (tester) async {
    await start(tester);
    await put('home', [
      draftOf(2),
      draftOf(3, payload: {'amount': 80}),
      draftOf(4, payload: {'type': 'income', 'amount': 500}),
    ]);
    ledgers.removeWhere((ledger) => ledger['id'] == 'home');
    await open(tester);
    await tap(tester, find.text('全部刪除'));
    expect(find.text('刪除「我們家」的 3 筆草稿？'), findsOneWidget);
    expect(find.textContaining('200'), findsOneWidget);
    expect(find.textContaining('500'), findsWidgets);
    await tap(tester, find.text('取消'));
    expect(service.pendingCount.value, 3);
    await tap(tester, find.text('全部刪除'));
    await tap(tester, find.text('刪除').last);
    expect(service.pendingCount.value, 0);
    expect(find.text('目前沒有離線草稿。'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('還沒問到帳本清單時，不說帳本已經不在', (tester) async {
    await start(tester);
    await put('home', [draftOf(2)]);
    await service.bind(userId: '', ledgerId: '');
    await api.logout();
    SharedPreferences.setMockInitialValues({'authCookie': 'authToken=t'});
    await tester.runAsync(api.init);
    ApiClient.testClientFactory = FakeServer().client;
    await service.bind(userId: 'u', ledgerId: '');
    await open(tester);
    expect(find.text('我們家（1）'), findsOneWidget);
    expect(find.textContaining('連上網路就會更新'), findsOneWidget);
    expect(find.text('全部改記到個人帳本'), findsNothing);
    await finish(tester);
  });

  testWidgets('換人登入看不到上一個人的草稿，換回來還在', (tester) async {
    await start(tester);
    await put('home', [draftOf(2)]);
    await service.refreshCount();
    expect(service.pendingCount.value, 1);
    await service.bind(userId: 'other', ledgerId: '');
    expect(service.pendingCount.value, 0);
    expect((await service.groups()).expand((g) => g.drafts), isEmpty);
    await service.bind(userId: 'u', ledgerId: '');
    expect(service.pendingCount.value, 1);
  });

  testWidgets('打開草稿頁才發現正在用的帳本不在了：回到個人帳本，草稿還看得到', (tester) async {
    await start(tester);
    await api.setActiveLedgerId('home');
    await service.bindLedger('home');
    await put('home', [
      draftOf(2, payload: {'note': '全聯'}),
    ]);
    ledgers.removeWhere((ledger) => ledger['id'] == 'home');
    await open(tester);
    expect(api.activeLedgerId, '');
    expect(find.text('個人帳本（目前使用）'), findsOneWidget);
    expect(find.text('全部改記到個人帳本'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('提醒與「更多」的筆數包含其他帳本，看得出是哪一本', (tester) async {
    await start(tester);
    await put('', [draftOf(1)]);
    await put('home', [draftOf(2), draftOf(3)]);
    ledgers.removeWhere((ledger) => ledger['id'] == 'home');
    await api.ledgers();
    await open(tester, Scaffold(body: TxDraftNotice(onTap: () {})));
    expect(find.text('3 筆還沒入帳'), findsOneWidget);
    expect(find.text('個人帳本 1 筆、我們家（已經不在） 2 筆'), findsOneWidget);

    await open(tester, morePage());
    expect(find.textContaining('3 筆還沒入帳'), findsOneWidget);
    await tap(tester, find.text('離線草稿'));
    expect(find.text('我們家（2）'), findsOneWidget);
    await finish(tester);
  });
}
