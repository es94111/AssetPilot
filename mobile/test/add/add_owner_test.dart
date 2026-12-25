// 記一筆屬於打開時的那本帳、那個人。換帳本、換人、還不知道是誰都不能放錯。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/offline/form_draft_store.dart';
import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/offline/offline_draft_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'add_harness.dart';

const _post = 'POST /api/transactions';

void main() {
  setUpAdd();
  final service = OfflineDraftService.instance;

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  /// 開記一筆，並記下每個請求屬於哪本帳。
  Future<List<(String, String?)>> open(
    WidgetTester tester,
    FakeServer server,
  ) async {
    phone(tester);
    await openAdd(tester, server);
    final seen = <(String, String?)>[];
    ApiClient.testClientFactory = () => _Spy(server.client(), seen);
    return seen;
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(saveButton);
    await tester.pumpAndSettle();
  }

  Future<void> moveTo(String ledger) async {
    await ApiClient.instance.setActiveLedgerId(ledger);
    await service.bindLedger(ledger);
  }

  group('記到一半換了帳本', () {
    testWidgets('連線時送到原本的帳本，並告訴使用者', (tester) async {
      await moveTo('home');
      final server = FakeServer();
      final seen = await open(tester, server);
      await press(tester, '120');
      await choose(tester, '咖啡');
      await moveTo('shared');
      await save(tester);
      expect(seen.where((s) => s.$1 == _post), [(_post, 'home')]);
      expect(find.textContaining(trKey('uiAddOtherLedger')), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('離線時草稿放在原本的帳本，新的帳本看不到', (tester) async {
      final server = FakeServer();
      await open(tester, server);
      await press(tester, '120');
      await choose(tester, '咖啡');
      await moveTo('shared');
      ConnectivityService.instance.isOnline.value = false;
      await save(tester);
      expect(await service.list(), isEmpty);
      // 從清單選回個人帳本時，識別碼不是空字串，也要找得到。
      await moveTo('personal:u');
      final draft = (await service.list()).single;
      expect(draft.payload, containsPair('amount', 120));
      expect(draft.ledgerId, '');
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('沒存就關閉，內容留在原本的帳本', (tester) async {
      final server = FakeServer();
      await open(tester, server);
      await press(tester, '120');
      await moveTo('shared');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(await FormDraftStore.load('u', 'shared'), isNull);
      expect(await FormDraftStore.load('u', ''), isNotNull);
    });
  });

  group('同一支手機兩個人輪流用', () {
    Future<void> login(String? cookie) async {
      FlutterSecureStorage.setMockInitialValues({'authCookie': ?cookie});
      await ApiClient.instance.init();
    }

    testWidgets('登出當下就解除綁定，各自只看得到自己的草稿', (tester) async {
      ApiClient.testClientFactory = FakeServer(
        on: (_, path, _) => path.endsWith('logout') ? reply({}) : null,
      ).client;
      addTearDown(() => login(null));
      await login('authToken=evan');
      await service.bind(userId: 'evan', ledgerId: '');
      await service.save(payload: {'amount': 1});
      expect(service.pendingCount.value, 1);

      await ApiClient.instance.logout();
      expect(service.userId, '');
      expect(service.pendingCount.value, 0);
      await login('authToken=mia');
      // 第二個人的資料還讀不到。
      expect(await service.restoreRememberedBinding(ledgerId: ''), isFalse);
      expect(await service.list(), isEmpty);
      await service.save(payload: {'amount': 2});
      await service.bind(userId: 'mia', ledgerId: '');
      expect((await service.list()).single.payload, {'amount': 2});

      await ApiClient.instance.logout();
      await login('authToken=evan');
      await service.bind(userId: 'evan', ledgerId: '');
      expect((await service.list()).single.payload, {'amount': 1});
    });

    test('還不知道是誰時存的，換人登入就不搬過去', () async {
      ApiClient.testClientFactory = FakeServer(
        on: (_, path, _) => path.endsWith('logout') ? reply({}) : null,
      ).client;
      addTearDown(() => login(null));
      await ApiClient.instance.logout();
      await login('authToken=evan');
      await service.bind(userId: '', ledgerId: '');
      await OfflineDraftStore.clearRememberedUserId();
      await service.save(payload: {'amount': 1});
      expect(await service.list(), hasLength(1));

      await ApiClient.instance.logout();
      await login('authToken=mia');
      await service.bind(userId: 'mia', ledgerId: '');
      expect(await service.list(), isEmpty);
    });
  });

  testWidgets('第一次登入、使用者還沒回來就記：草稿與沒存的內容之後都找得到', (tester) async {
    await service.bind(userId: '', ledgerId: '');
    await OfflineDraftStore.clearRememberedUserId();
    final server = FakeServer();
    await open(tester, server);
    await press(tester, '120');
    await choose(tester, '咖啡');
    ConnectivityService.instance.isOnline.value = false;
    await save(tester);
    await open(tester, server);
    await press(tester, '80');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await service.bind(userId: 'u', ledgerId: '');
    expect((await service.list()).single.payload, containsPair('amount', 120));
    expect(await FormDraftStore.load('u', ''), containsPair('amount', '80'));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('打開時還不知道是誰，存之前確認了：直接放到那個人的草稿', (tester) async {
    await service.bind(userId: '', ledgerId: '');
    await OfflineDraftStore.clearRememberedUserId();
    await open(tester, FakeServer());
    await press(tester, '120');
    await choose(tester, '咖啡');
    await service.bind(userId: 'u', ledgerId: '');
    ConnectivityService.instance.isOnline.value = false;
    await save(tester);
    expect(await service.list(), hasLength(1));
    await tester.pump(const Duration(seconds: 10));
  });

  test('舊版另外存在個人帳本識別碼底下的草稿，合在一起看得到', () async {
    await service.save(payload: {'amount': 1});
    final backend = OfflineDraftStore.overrideBackend!;
    final key = backend.keys.singleWhere((k) => k.endsWith('.u.personal'));
    final old = backend[key]!.replaceAll(
      RegExp('"clientRef":"[0-9a-f]+"'),
      '"clientRef":"${'c' * 32}"',
    );
    OfflineDraftStore.overrideBackend = {...backend, '$key:u': old};
    expect(await service.list(), hasLength(2));
    await service.discard((await service.list()).first);
    expect(await service.list(), hasLength(1));
  });
}

class _Spy extends http.BaseClient {
  _Spy(this.inner, this.seen);

  final http.Client inner;
  final List<(String, String?)> seen;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    seen.add((
      '${request.method} ${request.url.path}',
      request.headers[ApiClient.ledgerHeader],
    ));
    return inner.send(request);
  }
}
