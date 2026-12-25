// 第 67 次審查：記一筆與離線草稿的問題。每個測試證明一個問題，修好後應該全部通過。
import 'dart:io' show SocketException;

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/offline/offline_draft_core.dart';
import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'add/add_harness.dart';

class _Api implements OfflineDraftApi {
  @override
  Future<Map<String, dynamic>> createTransaction(Map<String, dynamic> body) =>
      Future.value({'id': 'posted', 'inserted': true});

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

class _Context implements DraftSendContext {
  @override
  bool get isLoggedIn => true;

  @override
  String get activeLedgerId => '';

  @override
  Future<bool> refreshLedgerReadOnly() async => false;
}

void main() {
  setUpAdd();

  Future<void> save(WidgetTester tester) async {
    await tester.tap(saveButton);
    await tester.pumpAndSettle();
  }

  /// 使用者看得到的字裡有沒有這一段。
  Finder says(String text) => find.textContaining(text, findRichText: true);

  testWidgets('再記一筆外幣消費，原本的卡已停用時，日圓金額不能變成台幣', (tester) async {
    final server = FakeServer();
    await openAdd(
      tester,
      server,
      TransactionFormScreen(
        copyOf: fixtureTxn({
          'amount': 5880,
          'originalAmount': 28000,
          'currency': 'JPY',
          'fxRate': '0.21',
          'accountId': '舊卡',
        }),
      ),
    );
    await save(tester);
    for (final body in server.sent('POST /api/transactions')) {
      expect((body['amount'], body['currency']), (28000, 'JPY'));
    }
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('自己選了日圓，切到轉帳再切回支出，幣別不能默默變回台幣', (tester) async {
    final server = FakeServer();
    await openAdd(
      tester,
      server,
      TransactionFormScreen(
        copyOf: fixtureTxn({
          'amount': 5880,
          'originalAmount': 28000,
          'currency': 'JPY',
          'fxRate': '0.21',
        }),
      ),
    );
    await tester.tap(find.text(trKey('featuresTransactionsTransfer')).first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.text(trKey('featuresTransactionsTypeLabelsExpense')).first,
    );
    await tester.pumpAndSettle();
    await choose(tester, '晚餐');
    await save(tester);
    for (final body in server.sent('POST /api/transactions')) {
      expect((body['amount'], body['currency']), (28000, 'JPY'));
    }
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('還不知道是哪位使用者時存的離線草稿，之後要找得到', (tester) async {
    // 從小工具冷啟動、網路很慢時，`/api/auth/me` 還沒回來就能記一筆。
    await OfflineDraftService.instance.bind(userId: '', ledgerId: '');
    await openAdd(tester, FakeServer());
    await press(tester, '120');
    await choose(tester, '咖啡');
    ConnectivityService.instance.isOnline.value = false;
    await save(tester);
    expect(says(trKey('offlineDraftsSavedHint')), findsOneWidget);

    await OfflineDraftService.instance.bind(userId: 'u', ledgerId: '');
    expect(await OfflineDraftService.instance.list(), hasLength(1));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('記到一半換了帳本，不能送到或存進新的帳本', (tester) async {
    // 記一筆開著時點了邀請連結，接受後回到原本的畫面。
    final server = FakeServer();
    await openAdd(tester, server);
    await press(tester, '120');
    await choose(tester, '咖啡');
    await ApiClient.instance.setActiveLedgerId('shared');
    await OfflineDraftService.instance.bindLedger('shared');
    ConnectivityService.instance.isOnline.value = false;
    await save(tester);
    final wrong = await OfflineDraftService.instance.list();
    expect(wrong, isEmpty, reason: '帳戶與分類是原本那本帳的');
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('一筆草稿送出的同時又存了新的草稿，新的不能不見', (tester) async {
    final service = OfflineDraftService.instance;
    OfflineDraftService.overrideApi = _Api();
    OfflineDraftService.overrideSendContext = _Context();
    addTearDown(() {
      OfflineDraftService.overrideApi = null;
      OfflineDraftService.overrideSendContext = null;
    });
    final lost = <int>[];
    // 兩件事錯開的時間不一定，每一種先後都要對。
    for (var gap = 0; gap < 20; gap++) {
      final first = await service.save(payload: {'amount': 1});
      final sending = service.submit(first);
      for (var i = 0; i < gap; i++) {
        await Future<void>.value();
      }
      final second = await service.save(payload: {'amount': 2});
      await sending;
      final left = [for (final d in await service.list()) d.clientRef];
      if (left.length != 1 || left.single != second.clientRef) lost.add(gap);
      for (final draft in await service.list()) {
        await service.discard(draft);
      }
    }
    expect(lost, isEmpty);
  });

  testWidgets('伺服器回應不是 JSON（例如公共 Wi-Fi 登入頁）時，不能顯示程式錯誤', (tester) async {
    await openAdd(
      tester,
      FakeServer(
        on: (method, path, _) =>
            method == 'POST' ? http.Response('<html>login</html>', 200) : null,
      ),
    );
    await press(tester, '120');
    await choose(tester, '咖啡');
    await save(tester);
    expect(shownAmount(tester), '120', reason: '內容要留著');
    expect(says('FormatException'), findsNothing);
  });

  testWidgets('修改交易時斷線，要說白話，不能顯示 SocketException', (tester) async {
    await openAdd(
      tester,
      FakeServer(
        on: (method, _, _) => method == 'PUT'
            ? throw const SocketException('Failed host lookup')
            : null,
      ),
      TransactionFormScreen(existing: fixtureTxn()),
    );
    await press(tester, '500');
    await save(tester);
    expect(shownAmount(tester), '500', reason: '內容要留著');
    expect(says('SocketException'), findsNothing);
  });

  testWidgets('修改交易要帶上看到的版本，別的裝置剛改過才不會被蓋掉', (tester) async {
    final server = FakeServer();
    await openAdd(
      tester,
      server,
      TransactionFormScreen(existing: fixtureTxn({'updatedAt': 1000})),
    );
    await press(tester, '500');
    await save(tester);
    expect(
      server.sent('PUT /api/transactions/old').single,
      containsPair('expectedUpdatedAt', 1000),
    );
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('在共享帳本記一筆，不能把共享帳本的數字寫到桌面小工具', (tester) async {
    await ApiClient.instance.setActiveLedgerId('shared');
    await OfflineDraftService.instance.bindLedger('shared');
    final server = FakeServer();
    await openAdd(tester, server);
    await press(tester, '120');
    await choose(tester, '咖啡');
    await save(tester);
    expect(server.calls, ['POST /api/transactions']);
    expect(
      server.reads.where((url) => url.contains('/api/dashboard')),
      isEmpty,
    );
    await tester.pump(const Duration(seconds: 10));
  });
}
