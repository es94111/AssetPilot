// 記一筆的安全規則：不記成兩筆、不記到別的地方、沒有確認就不入帳。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/offline/offline_draft_core.dart';
import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'add_harness.dart';

const _post = 'POST /api/transactions';
const _transfer = 'POST /api/transactions/transfer';

Finder _key(String name) => find.byKey(ValueKey(name));

void main() {
  setUpAdd();

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(saveButton);
    await tester.pumpAndSettle();
  }

  Future<void> coffee(WidgetTester tester, [String amount = '120']) async {
    await press(tester, amount);
    await choose(tester, '咖啡');
  }

  /// 送出後 App 被關掉：伺服器沒有回應前，畫面整個消失，再重新打開接續。
  Future<void> killedWhileSaving(WidgetTester tester, FakeServer server) async {
    await tester.tap(saveButton);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  group('不會記成兩筆', () {
    testWidgets('被拒絕後修改再存，沿用同一個識別碼', (tester) async {
      phone(tester);
      var reject = true;
      final server = FakeServer(
        on: (method, path, _) =>
            reject && method == 'POST' ? reply({'error': '日期格式無效'}, 400) : null,
      );
      final result = await openAdd(tester, server);
      await coffee(tester);
      await save(tester);
      expect(find.text('日期格式無效'), findsOneWidget);
      expect(result.value, 'open');
      expect(shownAmount(tester), '120', reason: '內容要留著');
      reject = false;
      await save(tester);
      final refs = server.sent(_post).map((b) => b['clientRef']).toSet();
      expect(refs, hasLength(1));
      expect(result.value, isTrue);
    });

    testWidgets('存檔中重按，只送一次；也不能關掉', (tester) async {
      phone(tester);
      final server = FakeServer();
      final result = await openAdd(tester, server);
      await coffee(tester);
      await tester.tap(saveButton);
      await tester.tap(saveButton);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(server.sent(_post), hasLength(1));
      expect(result.value, isTrue);
    });

    testWidgets('送出途中被關掉，接續後用同一個識別碼，內容改過就更新', (tester) async {
      phone(tester);
      String? recorded;
      final server = FakeServer(
        on: (method, path, body) {
          if ('$method $path' != _post) return null;
          if (recorded == body['clientRef']) {
            return reply({'id': 'first', 'inserted': false}, 201);
          }
          recorded = body['clientRef'] as String;
          return null;
        },
      );
      await openAdd(tester, server);
      await coffee(tester);
      await killedWhileSaving(tester, server);
      if (server.sent(_post).isEmpty) fail('前提：第一次已經送出');

      // 成功時會清掉留著的內容；這裡模擬回應沒有回到 App。
      final first = server.sent(_post).single;
      await _keepAttempt(first, transfer: false);
      await openAdd(tester, server);
      await tester.tap(find.text('接續'));
      await tester.pumpAndSettle();
      await tester.longPress(find.bySemanticsLabel('刪除一個數字，長按全部清除'));
      await press(tester, '150');
      await save(tester);
      expect(server.sent(_post).last['clientRef'], first['clientRef']);
      expect(
        server.sent('PUT /api/transactions/first').single,
        containsPair('amount', 150),
      );
    });

    testWidgets('轉帳可能已經記好又改過：先刪掉上次那一筆，再用新的識別碼重記', (tester) async {
      phone(tester);
      final server = FakeServer();
      final first = {
        'fromAccountId': '行動支付',
        'toAccountId': '薪轉戶',
        'amount': 500,
        'date': fixtureToday,
        'note': '',
        'clientRef': 'f' * 32,
      };
      await _keepAttempt(first, transfer: true);
      await openAdd(tester, server);
      await tester.tap(find.text('接續'));
      await tester.pumpAndSettle();
      await press(tester, '0');
      expect(shownAmount(tester), '5,000');
      await save(tester);
      expect(server.calls, [
        _transfer,
        'DELETE /api/transactions/out-1',
        _transfer,
      ]);
      final sent = server.sent(_transfer);
      expect(sent.first, first);
      expect(sent.last['amount'], 5000);
      expect(sent.last['clientRef'], isNot(first['clientRef']));
    });

    testWidgets('可能已經記好又改過，斷線時不放進草稿，留在畫面上', (tester) async {
      phone(tester);
      final server = FakeServer();
      await _keepAttempt({
        ..._coffeeBody,
        'clientRef': 'e' * 32,
      }, transfer: false);
      await openAdd(tester, server);
      await tester.tap(find.text('接續'));
      await tester.pumpAndSettle();
      await press(tester, '0');
      ConnectivityService.instance.isOnline.value = false;
      await save(tester);
      expect(find.textContaining('上次可能已經記好'), findsOneWidget);
      expect(await OfflineDraftService.instance.list(), isEmpty);
      expect(server.calls, isEmpty);
    });

    testWidgets('上次已經記好、這次更新失敗：不說已存，留在畫面上', (tester) async {
      phone(tester);
      final server = FakeServer(
        on: (method, path, _) => switch (method) {
          'POST' when path == '/api/transactions' => reply({
            'id': 'first',
            'inserted': false,
          }, 201),
          'PUT' => reply({'error': '忙碌'}, 503),
          _ => null,
        },
      );
      final result = await openAdd(tester, server);
      await coffee(tester);
      await save(tester);
      expect(result.value, 'open');
      expect(find.textContaining('已記 '), findsNothing);
      expect(await OfflineDraftService.instance.list(), isEmpty);

      // 接著斷線再按一次：帳上是哪個金額還不知道，不能當成草稿，
      // 否則之後送出時伺服器認得識別碼，會留著舊的金額。
      ConnectivityService.instance.isOnline.value = false;
      await save(tester);
      expect(result.value, 'open');
      expect(await OfflineDraftService.instance.list(), isEmpty);

      ConnectivityService.instance.isOnline.value = true;
      server.on = (method, path, _) => method == 'POST'
          ? reply({'id': 'first', 'inserted': false}, 201)
          : null;
      await save(tester);
      expect(result.value, isTrue);
      expect(
        server.sent('PUT /api/transactions/first').last,
        containsPair('amount', 120),
      );
      expect(
        server.sent(_post).map((b) => b['clientRef']).toSet(),
        hasLength(1),
      );
    });
  });

  group('離線', () {
    testWidgets('存成草稿，不送出也不說已記', (tester) async {
      phone(tester);
      final server = FakeServer();
      final result = await openAdd(tester, server);
      await coffee(tester);
      ConnectivityService.instance.isOnline.value = false;
      await save(tester);
      expect(server.calls, isEmpty);
      expect(result.value, isTrue);
      expect(find.text(trKey('offlineDraftsSavedHint')), findsOneWidget);
      expect(find.text('復原'), findsNothing);
      final draft = (await OfflineDraftService.instance.list()).single;
      expect(draft.status, OfflineDraftStatus.pending);
      expect(draft.payload, containsPair('amount', 120));
      ConnectivityService.instance.isOnline.value = true;
      await tester.pumpAndSettle();
      expect(server.calls, isEmpty, reason: '恢復連線也不會自己送出');
    });

    testWidgets('連續記帳時草稿分開算，識別碼不重複', (tester) async {
      phone(tester);
      final server = FakeServer();
      await openAdd(tester, server);
      await tester.tap(_key('add-continuous'));
      await coffee(tester);
      await save(tester);
      ConnectivityService.instance.isOnline.value = false;
      await coffee(tester, '80');
      await save(tester);
      expect(find.text('已記 1 筆・120・草稿 1 筆'), findsOneWidget);
      final draft = (await OfflineDraftService.instance.list()).single;
      expect(draft.clientRef, isNot(server.sent(_post).single['clientRef']));
    });
  });

  testWidgets('唯讀帳本在存檔前就擋下，離線也一樣', (tester) async {
    phone(tester);
    final server = FakeServer();
    await ApiClient.instance.setActiveLedgerId('shared');
    await openAdd(tester, server);
    await coffee(tester);
    // 記到一半，擁有者把這本帳改成只能看。
    await ApiClient.instance.setActiveLedgerId('shared', readOnly: true);
    ConnectivityService.instance.isOnline.value = false;
    await save(tester);
    expect(find.text(trKey('ledgerReadOnlyNotice')), findsOneWidget);
    expect(server.calls, isEmpty);
    expect(await OfflineDraftService.instance.list(), isEmpty);
  });

  testWidgets('復原前換了帳本，不會刪到別本帳', (tester) async {
    phone(tester);
    final server = FakeServer();
    await openAdd(tester, server);
    await coffee(tester);
    await save(tester);
    await ApiClient.instance.setActiveLedgerId('other');
    await tester.tap(find.text('復原'));
    await tester.pumpAndSettle();
    expect(server.calls, [_post]);
    expect(find.textContaining('沒有復原'), findsOneWidget);
  });

  group('停用的信用卡', () {
    testWidgets('支出選不到；收入仍然可以選（退款）', (tester) async {
      phone(tester);
      await openAdd(tester, FakeServer());
      await tester.tap(_key('add-account'));
      await tester.pumpAndSettle();
      expect(find.text('舊卡'), findsNothing);
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      await tester.tap(find.text('收入'));
      await tester.pumpAndSettle();
      await tester.tap(_key('add-account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('舊卡'));
      await tester.pumpAndSettle();
      // 切回支出時要換成可以用的帳戶。
      await tester.tap(find.text('支出'));
      await tester.pumpAndSettle();
      expect(find.text('舊卡'), findsNothing);
    });

    testWidgets('捷徑指定停用的卡時不採用', (tester) async {
      phone(tester);
      final server = FakeServer();
      await openAdd(
        tester,
        server,
        const TransactionFormScreen(initialAccount: '舊卡'),
      );
      await coffee(tester);
      await save(tester);
      expect(server.sent(_post).single['accountId'], isNot('舊卡'));
    });

    testWidgets('原本就記在停用卡的消費還能修改', (tester) async {
      phone(tester);
      final server = FakeServer();
      await openAdd(
        tester,
        server,
        TransactionFormScreen(existing: fixtureTxn({'accountId': '舊卡'})),
      );
      await press(tester, '400');
      await tester.tap(find.text('存好修改'));
      await tester.pumpAndSettle();
      expect(
        server.sent('PUT /api/transactions/old').single,
        containsPair('accountId', '舊卡'),
      );
    });
  });

  group('日期用帳本時區', () {
    testWidgets('手機還在前一天時，仍記成帳本的今天', (tester) async {
      phone(tester);
      // 伺服器說帳本時區已經是 12/25 清晨。
      LedgerClock.overrideUtcNow = () => DateTime.utc(2026, 12, 24, 22, 30);
      final server = FakeServer(
        on: (_, path, _) => path == '/api/home'
            ? reply({'today': '2026-12-25', 'hour': 6.5})
            : null,
      );
      await openAdd(tester, server);
      expect(find.text('今天'), findsOneWidget);
      await coffee(tester);
      await save(tester);
      expect(server.sent(_post).single, containsPair('date', '2026-12-25'));
    });

    testWidgets('打開後過了午夜才存，今天就是新的一天', (tester) async {
      phone(tester);
      final server = FakeServer();
      await openAdd(tester, server);
      await coffee(tester);
      LedgerClock.overrideUtcNow = () => DateTime.utc(2026, 12, 24, 16, 1);
      await save(tester);
      expect(server.sent(_post).single, containsPair('date', '2026-12-25'));
    });
  });

  testWidgets('標籤只讀目前的帳本', (tester) async {
    phone(tester);
    await ApiClient.instance.setActiveLedgerId('shared');
    final headers = <String, String?>{};
    final server = FakeServer();
    ApiClient.testClientFactory = () => _Spy(server.client(), headers);
    await ApiClient.instance.tags();
    expect(headers['/api/tags'], 'shared');
  });
}

const _coffeeBody = {
  'type': 'expense',
  'amount': 120,
  'currency': 'TWD',
  'date': fixtureToday,
  'categoryId': '咖啡',
  'accountId': '行動支付',
  'note': '',
  'excludeFromStats': false,
  'tagIds': <String>[],
};

/// 寫一份「已經送出、沒收到回應」的內容，等同送出途中 App 被系統關掉。
Future<void> _keepAttempt(
  Map<String, dynamic> sent, {
  required bool transfer,
}) => keepUnfinished({
  'type': transfer ? 'transfer' : 'expense',
  'amount': '${sent['amount']}',
  'currency': 'TWD',
  'fxRate': '',
  'fxFee': '',
  'date': sent['date'],
  'categoryId': sent['categoryId'],
  'categoryName': sent['categoryId'],
  'accountId': transfer ? sent['fromAccountId'] : sent['accountId'],
  'toAccountId': sent['toAccountId'],
  'note': '',
  'excludeFromStats': false,
  'tagIds': <String>[],
  'photos': <String>[],
  'transactionRef': transfer ? '1' * 32 : sent['clientRef'],
  'transferRef': transfer ? sent['clientRef'] : '2' * 32,
  'attempt': {
    'transfer': transfer,
    'ref': sent['clientRef'],
    'body': {...sent}..remove('clientRef'),
  },
});

class _Spy extends http.BaseClient {
  _Spy(this.inner, this.seen);

  final http.Client inner;
  final Map<String, String?> seen;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    seen[request.url.path] = request.headers[ApiClient.ledgerHeader];
    return inner.send(request);
  }
}
