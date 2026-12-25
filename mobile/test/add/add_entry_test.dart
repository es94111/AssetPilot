// 從 Siri、捷徑、小工具與通知草稿進來，都要由人確認才入帳。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/platform/notification_capture.dart';
import 'package:assetpilot/screens/add/add_form.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'add_harness.dart';

const _post = 'POST /api/transactions';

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

  group('再記一筆', () {
    testWidgets('內容相同、日期是今天，按存好才入帳', (tester) async {
      phone(tester);
      final server = FakeServer();
      final old = fixtureTxn({
        'date': '2026-11-02',
        'fxFee': 30,
        'tags': [
          {'id': 'home', 'name': '家用', 'isActive': true},
          {'id': 'old', 'name': '停用的', 'isActive': false},
        ],
      });
      await openAdd(tester, server, TransactionFormScreen(copyOf: old));
      expect(server.calls, isEmpty);
      await save(tester);
      final body = server.sent(_post).single;
      expect(body, containsPair('date', '2026-12-24'));
      expect(body, containsPair('amount', old.originalAmount));
      expect(body, containsPair('categoryId', old.categoryId));
      expect(body, containsPair('accountId', old.accountId));
      expect(body, containsPair('note', old.note));
      expect(body, containsPair('tagIds', ['home']));
      expect(body.keys, isNot(contains('fxRate')));
      expect(body.keys, isNot(contains('fxFee')));
    });

    test('從轉入那一筆再記，轉出與轉入不會相反', () {
      final form = AddForm(
        copyOf: fixtureTxn({
          'type': 'transfer_in',
          'accountId': '薪轉戶',
          'toAccountId': '行動支付',
        }),
      );
      addTearDown(form.dispose);
      expect(form.isTransfer, isTrue);
      expect((form.accountId, form.toAccountId), ('行動支付', '薪轉戶'));
    });
  });

  group('Siri、捷徑、小工具', () {
    testWidgets('帶入金額、分類、帳戶與類型，仍要按存好', (tester) async {
      phone(tester);
      final server = FakeServer();
      await openAdd(
        tester,
        server,
        const TransactionFormScreen(
          initialType: 'income',
          initialAmount: '500',
          initialAccount: '薪轉戶',
          initialCategory: '獎金',
        ),
      );
      expect(shownAmount(tester), '500');
      expect(find.text('薪轉戶'), findsOneWidget);
      expect(server.calls, isEmpty, reason: '沒有確認不能入帳');
      await save(tester);
      final body = server.sent(_post).single;
      expect(body, containsPair('type', 'income'));
      expect(body, containsPair('categoryId', '獎金'));
      expect(body, containsPair('accountId', '薪轉戶'));
    });

    testWidgets('找不到的名稱不猜，要自己選', (tester) async {
      phone(tester);
      final server = FakeServer();
      await openAdd(
        tester,
        server,
        const TransactionFormScreen(
          initialAmount: '-5',
          initialAccount: '不存在',
          initialCategory: '不存在',
        ),
      );
      expect(shownAmount(tester), '0');
      await press(tester, '120');
      await save(tester);
      expect(find.text('選一個分類'), findsOneWidget);
      expect(server.calls, isEmpty);
    });

    testWidgets('食物捷徑依時間選早午晚餐', (tester) async {
      phone(tester);
      await fixtureZone();
      final server = FakeServer();
      await openAdd(
        tester,
        server,
        const TransactionFormScreen(
          initialType: 'expense',
          initialCategoryShortcut: 'food',
          initialCategory: 'food',
        ),
      );
      await press(tester, '90');
      await save(tester);
      expect(server.sent(_post).single, containsPair('categoryId', '午餐'));
    });
  });

  group('通知草稿', () {
    const channel = MethodChannel('assetpilot/notification_capture');
    final id = 'a' * 32;
    late List<MethodCall> native;

    NotificationDraft draft([Map<String, Object?> more = const {}]) =>
        NotificationDraft.fromMap('u', {
          'id': id,
          'sourceName': 'LINE Pay',
          'merchant': '路易莎',
          'status': 'ready',
          'amount': '120',
          'currency': 'TWD',
          ...more,
        });

    /// 確認通知草稿一定要是登入狀態。
    Future<void> login(String? cookie) async {
      FlutterSecureStorage.setMockInitialValues({'authCookie': ?cookie});
      await ApiClient.instance.init();
    }

    Future<void> listen(WidgetTester tester) async {
      phone(tester);
      await login('authToken=test');
      native = [];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        native.add(call);
        return call.method == 'saveEdits' ? true : null;
      });
      NotificationCapturePlatform.snapshot.value =
          NotificationCaptureSnapshot.fromMap({'ownerId': 'u', 'drafts': []});
      addTearDown(() async {
        await login(null);
        messenger.setMockMethodCallHandler(channel, null);
        NotificationCapturePlatform.snapshot.value =
            const NotificationCaptureSnapshot();
      });
    }

    Future<void> fill(WidgetTester tester) async {
      await tester.tap(_key('add-account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('現金回饋卡'));
      await tester.pumpAndSettle();
      await choose(tester, '咖啡');
    }

    testWidgets('日期、分類、帳戶都要人選過，按確認才入帳', (tester) async {
      await listen(tester);
      final server = FakeServer();
      await openAdd(
        tester,
        server,
        TransactionFormScreen(notificationDraft: draft()),
      );
      await tester.tap(find.text('確認入帳'));
      await tester.pumpAndSettle();
      expect(server.calls, isEmpty, reason: '還沒選日期');
      await tester.tap(_key('add-date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('今天').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('確認入帳'));
      await tester.pumpAndSettle();
      expect(find.text('選一個分類'), findsOneWidget);
      await fill(tester);
      expect(server.calls, isEmpty);
      await tester.tap(find.text('確認入帳'));
      await tester.pumpAndSettle();
      final body = server.sent(_post).single;
      expect(body, containsPair('clientRef', id));
      expect(body, containsPair('date', fixtureToday));
      expect(native.map((c) => c.method), ['saveEdits', 'discard']);
    });

    testWidgets('連線失敗時草稿留著，不說已記，也不變成離線草稿', (tester) async {
      await listen(tester);
      final server = FakeServer(
        on: (method, _, _) =>
            method == 'POST' ? reply({'error': '忙碌'}, 503) : null,
      );
      final result = await openAdd(
        tester,
        server,
        TransactionFormScreen(notificationDraft: draft({'date': fixtureToday})),
      );
      await fill(tester);
      await tester.tap(find.text('確認入帳'));
      await tester.pumpAndSettle();
      expect(result.value, 'open');
      expect(
        find.text(trKey('notificationCaptureConfirmLater')),
        findsOneWidget,
      );
      expect(native.map((c) => c.method), isNot(contains('discard')));
      expect(await OfflineDraftService.instance.list(), isEmpty);
    });

    testWidgets('只能在個人帳本確認', (tester) async {
      await listen(tester);
      await ApiClient.instance.setActiveLedgerId('shared');
      final server = FakeServer();
      await openAdd(
        tester,
        server,
        TransactionFormScreen(notificationDraft: draft()),
      );
      expect(
        find.text(trKey('notificationCapturePersonalLedger')),
        findsOneWidget,
      );
      await tester.tap(find.text('確認入帳'));
      await tester.pumpAndSettle();
      expect(server.calls, isEmpty);
    });

    testWidgets('幣別是付款的幣別，換帳戶不會跟著變', (tester) async {
      await listen(tester);
      final server = FakeServer();
      await openAdd(
        tester,
        server,
        TransactionFormScreen(
          notificationDraft: draft({
            'amount': '12.34',
            'currency': 'USD',
            'date': fixtureToday,
          }),
        ),
      );
      await fill(tester);
      await tester.tap(find.text('確認入帳'));
      await tester.pumpAndSettle();
      final body = server.sent(_post).single;
      expect(body, containsPair('currency', 'USD'));
      expect(body, containsPair('amount', 12.34));
    });
  });
}
