// 第 67 次審查：首頁、清單與記一筆之間的問題，用整個 App 的外框測。修好後應該全部通過。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/app.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/offline/form_draft_store.dart';
import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/offline/offline_draft_store.dart';
import 'package:assetpilot/platform/notification_capture.dart';
import 'package:assetpilot/screens/add/add_loader.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/home/home_controller.dart';
import 'package:assetpilot/screens/home/home_data.dart';
import 'package:assetpilot/screens/home/home_widgets_sync.dart';
import 'package:assetpilot/screens/transaction_detail_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'home/fixture.dart';
import 'plugin_mocks.dart';

void main() {
  late FakeHomeServer server;
  late List<Json> rows;
  late Object? Function() me;

  /// 伺服器上的帳：清單、首頁最近交易都從 [rows] 來。
  void prepare(WidgetTester tester) {
    mockPlugins(tester);
    rows = [
      {
        'id': 'old',
        'type': 'expense',
        'amount': 390,
        'date': '2026-12-20',
        'categoryId': 'lunch',
        'accountId': 'cash',
        'note': '和風拉麵',
      },
    ];
    me = () => {
      'user': {'id': 'evan'},
    };
    server = FakeHomeServer()..install();
    server.others['/api/auth/me'] = (_) => me();
    server.others['/api/accounts'] = (_) => [
      {'id': 'cash', 'name': '錢包', 'category': 'cash', 'currency': 'TWD'},
    ];
    server.others['/api/categories'] = (_) => [
      {'id': 'food', 'name': '餐飲', 'type': 'expense', 'parentId': ''},
      {'id': 'lunch', 'name': '午餐', 'type': 'expense', 'parentId': 'food'},
    ];
    server.others['/api/transactions'] = (request) {
      if (request.method != 'POST') return {'data': rows, 'totalPages': 1};
      rows = [
        {
          'id': 'new',
          'type': 'expense',
          'amount': 120,
          'date': '2026-12-24',
          'categoryId': 'lunch',
          'accountId': 'cash',
          'note': '剛記的這一筆',
        },
        ...rows,
      ];
      return {'id': 'new', 'twdAmount': 120, 'fxFee': 0, 'inserted': true};
    };
    OfflineDraftStore.overrideBackend = {};
    FormDraftStore.overrideBackend = {};
    AddLoader.forget();
    LedgerClock.reset();
    LedgerClock.overrideUtcNow = () => DateTime.utc(2026, 12, 24, 6, 32);
    addTearDown(() async {
      OfflineDraftService.instance.pause();
      OfflineDraftService.overrideApi = null;
      OfflineDraftService.overrideSendContext = null;
      await OfflineDraftService.instance.bind(userId: '', ledgerId: '');
      OfflineDraftStore.overrideBackend = null;
      FormDraftStore.overrideBackend = null;
      LedgerClock.overrideUtcNow = null;
      LedgerClock.reset();
    });
    tester.view
      ..physicalSize = const Size(400, 2600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: HomeShell(onLoggedOut: () {}),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> add(WidgetTester tester) async {
    await tester.tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.button == true &&
            widget.properties.label == trKey('mobileLegacyAddTransaction'),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> login(String cookie) async {
    FlutterSecureStorage.setMockInitialValues({'authCookie': cookie});
    await ApiClient.instance.init();
  }

  testWidgets('從首頁打開的交易清單，按＋記一筆之後要出現新的那筆', (tester) async {
    prepare(tester);
    await open(tester);
    await tester.tap(find.text(trKey('uiHomeRecentAll')).first);
    await tester.pumpAndSettle();
    expect(find.text('和風拉麵'), findsWidgets);

    await add(tester);
    for (final key in ['1', '2', '0']) {
      await tester.tap(find.bySemanticsLabel(key).last);
    }
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('add-category-lunch')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('add-save')));
    await tester.pumpAndSettle();
    expect(server.to('/api/transactions', 'POST'), hasLength(1));
    expect(find.text('剛記的這一筆'), findsWidgets);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('換人登入、讀不到使用者資料時，不能拿到上一個人的草稿與沒存的內容', (tester) async {
    prepare(tester);
    final service = OfflineDraftService.instance;
    await login('authToken=evan');
    await service.bind(userId: 'evan', ledgerId: '');
    await service.save(payload: {'amount': 999, 'note': '上一個人的草稿'});
    await FormDraftStore.save('evan', '', {
      'type': 'expense',
      'amount': '888',
      'currency': 'TWD',
      'note': '上一個人沒存的',
      'categoryName': '上一個人的分類',
      'tagIds': <String>[],
      'photos': <String>[],
    });
    server.others['/api/auth/logout'] = (_) => {'ok': true};
    await ApiClient.instance.logout();

    await login('authToken=other');
    addTearDown(ApiClient.instance.logout);
    server.broken.add('/api/auth/me');
    await open(tester);
    expect(ApiClient.instance.isLoggedIn, isTrue);
    expect(await service.list(), isEmpty, reason: '這是上一個人的離線草稿');
    await add(tester);
    expect(find.text(trKey('uiAddResume')), findsNothing);
  });

  testWidgets('剛開 App 學到的帳本時區，確認使用者之後還要記得', (tester) async {
    prepare(tester);
    await login('authToken=evan');
    addTearDown(ApiClient.instance.logout);
    // 帳本在 UTC+13，測試的電腦不會剛好是這個時區。
    server.home
      ..['today'] = '2026-12-24'
      ..['hour'] = 19.53;
    await open(tester);
    expect(OfflineDraftService.instance.userId, 'evan');
    expect(LedgerClock.now(), DateTime(2026, 12, 24, 19, 32));
  });

  testWidgets('帳本已經是新的月份時，剛開 App 的交易清單要從那個月開始', (tester) async {
    prepare(tester);
    LedgerClock.overrideUtcNow = () => DateTime.utc(2026, 12, 31, 20);
    server.home
      ..['today'] = '2027-01-01'
      ..['hour'] = 9.0
      ..['yearMonth'] = '2027-01';
    await open(tester);
    final months = [
      for (final request in server.to('/api/transactions'))
        request.url.queryParameters['dateFrom'],
    ];
    expect(months.last, '2027-01-01');
  });

  testWidgets('離線草稿在背景重送成功後，首頁要重新讀取', (tester) async {
    prepare(tester);
    await login('authToken=evan');
    addTearDown(ApiClient.instance.logout);
    await open(tester);
    final api = _FlakyApi();
    OfflineDraftService.overrideApi = api;
    final service = OfflineDraftService.instance;
    final draft = await service.save(payload: {'amount': 120});
    final first = await service.submit(draft);
    expect(first.outcome, DraftSubmitOutcome.retryLater);
    final before = server.to('/api/home').length;
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(api.posted, 1);
    expect(await service.list(), isEmpty);
    expect(server.to('/api/home').length, greaterThan(before));
  });

  testWidgets('從首頁打開的清單裡換帳本，整個 App 都要跟著換', (tester) async {
    prepare(tester);
    await ApiClient.instance.setActiveLedgerId('shared');
    server.others['/api/ledgers'] = (_) => [
      {'id': 'personal:evan', 'name': '', 'role': 'owner', 'isPersonal': true},
      {'id': 'shared', 'name': '家用帳本', 'role': 'owner', 'isShared': true},
    ];
    await open(tester);
    // 付款通知的草稿只能記到個人帳本，頁面上有「換帳本」。
    NotificationCapturePlatform.supported.value = true;
    NotificationCapturePlatform.snapshot.value =
        NotificationCaptureSnapshot.fromMap({
          'ownerId': 'evan',
          'drafts': [
            {
              'id': 'a' * 32,
              'sourceName': '銀行',
              'status': 'ready',
              'amount': '120',
            },
          ],
        });
    addTearDown(() {
      NotificationCapturePlatform.supported.value = false;
      NotificationCapturePlatform.snapshot.value =
          const NotificationCaptureSnapshot();
    });
    await tester.tap(find.text(trKey('uiHomeRecentAll')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(ApIcons.inbox).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(trKey('notificationCaptureDrafts')).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(trKey('notificationCapturePersonalLedger')));
    await tester.pumpAndSettle();
    final before = server.to('/api/home').length;
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('ledger-personal:evan')),
        matching: find.text(trKey('uiAppSettingsSwitch')),
      ),
    );
    await tester.pumpAndSettle();
    expect(ApiClient.instance.activeLedgerId, 'personal:evan');
    expect(
      server.to('/api/home').length,
      greaterThan(before),
      reason: '首頁還是共享帳本的數字，按＋卻會記到個人帳本',
    );
  });

  testWidgets('網路慢時連按首頁的轉帳兩下，只打開一頁明細', (tester) async {
    prepare(tester);
    server.home['recent'] = [
      {
        'id': 'out',
        'type': 'transfer_out',
        'amount': 500,
        'date': '2026-12-24',
        'accountId': 'cash',
        'toAccountId': 'bank',
        'accountName': '錢包',
        'note': '存錢',
      },
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: const DashboardScreen(preferenceUserId: 'evan'),
      ),
    );
    await tester.pumpAndSettle();
    final gate = Completer<void>();
    ApiClient.testClientFactory = () => MockClient((request) async {
      if (request.url.path == '/api/accounts') await gate.future;
      return server.handle(request);
    });
    final row = find.descendant(
      of: find.byKey(const ValueKey('home-recent')),
      matching: find.byType(ApRow),
    );
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(row);
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(
      find.byType(TransactionDetailScreen, skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('比較慢的舊回應，不能把待處理的數字改回去', (tester) async {
    prepare(tester);
    final home = HomeController(userId: 'evan');
    addTearDown(home.dispose);
    Json todo(int invoices) => demo('home')
      ..['todo'] = {
        'invoices': invoices,
        'uncategorized': 0,
        'recurring': 0,
        'shortfall': null,
      };
    final slow = Completer<void>();
    var asked = 0;
    ApiClient.testClientFactory = () => MockClient((request) async {
      if (request.url.path != '/api/home') return server.handle(request);
      if (asked++ == 0) {
        await slow.future;
        return reply(todo(3));
      }
      return reply(todo(1));
    });
    final first = home.load();
    await home.load();
    expect(home.todoCount, 1);
    slow.complete();
    await first;
    expect(home.data!.todo.invoices, 1);
    expect(home.todoCount, 1);
  });

  testWidgets('換到共享帳本再選回個人帳本，桌面小工具要繼續更新', (tester) async {
    prepare(tester);
    FlutterSecureStorage.setMockInitialValues({
      'authCookie': 'authToken=test-only',
    });
    await ApiClient.instance.init();
    // 切換帳本時，個人帳本的識別碼是 personal:<使用者>，不是空字串。
    await ApiClient.instance.setActiveLedgerId('personal:evan');
    syncHomeWidgets(HomeData.fromJson(demo('home')));
    await tester.pumpAndSettle();
    expect(server.to('/api/recurring'), isNotEmpty);
  });
}

/// 第一次回 500，之後成功。
class _FlakyApi implements OfflineDraftApi {
  int _calls = 0;
  int posted = 0;

  @override
  Future<Map<String, dynamic>> createTransaction(
    Map<String, dynamic> body,
  ) async {
    if (_calls++ == 0) throw ApiException(500, '忙碌中');
    posted++;
    return {'id': 'posted', 'inserted': true};
  }

  @override
  Future<Map<String, dynamic>> transfer(Map<String, dynamic> body) async =>
      const {};

  @override
  Future<void> updateTransaction(String id, Map<String, dynamic> body) async {}

  @override
  Future<void> deleteTransaction(String id) async {}

  @override
  Future<void> uploadTransactionPhotos(String id, List<String> paths) async {}
}
