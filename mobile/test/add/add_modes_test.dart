// 轉帳與編輯沿用同一個畫面。
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'add_harness.dart';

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

  group('轉帳', () {
    Future<void> open(WidgetTester tester, FakeServer server) async {
      phone(tester);
      await openAdd(
        tester,
        server,
        const TransactionFormScreen(initialType: 'transfer'),
      );
    }

    Future<void> pickTo(WidgetTester tester, String name) async {
      await tester.tap(_key('add-to'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
    }

    testWidgets('寫出轉出後的餘額，對調後送出', (tester) async {
      final server = FakeServer();
      await open(tester, server);
      await press(tester, '500');
      expect(find.text('740'), findsOneWidget);
      await save(tester);
      expect(find.text('選擇轉入帳戶'), findsOneWidget);
      await pickTo(tester, '薪轉戶');
      await tester.tap(find.byTooltip('轉出和轉入對調'));
      await tester.pumpAndSettle();
      expect(find.text('185,900'), findsOneWidget);
      await save(tester);
      final body = server.sent('POST /api/transactions/transfer').single;
      expect(body, containsPair('fromAccountId', '薪轉戶'));
      expect(body, containsPair('toAccountId', '行動支付'));
      expect(find.text('已記 轉帳 500'), findsOneWidget);
      await tester.tap(find.text('復原'));
      await tester.pumpAndSettle();
      expect(server.calls.last, 'DELETE /api/transactions/out-1');
    });

    testWidgets('幣別不同先擋下來', (tester) async {
      final server = FakeServer();
      await open(tester, server);
      await press(tester, '500');
      await pickTo(tester, '日幣帳戶');
      await save(tester);
      expect(find.textContaining('幣別不同'), findsOneWidget);
      expect(server.calls, isEmpty);
    });
  });

  group('編輯', () {
    testWidgets('標題不同、沒有連續與類型切換；打數字會取代原本的金額', (tester) async {
      phone(tester);
      final server = FakeServer();
      await openAdd(
        tester,
        server,
        TransactionFormScreen(existing: fixtureTxn()),
      );
      expect(find.text('編輯支出'), findsOneWidget);
      expect(_key('add-continuous'), findsNothing);
      expect(find.text('收入'), findsNothing);
      await press(tester, '350');
      expect(shownAmount(tester), '350');
      await tester.tap(find.text('存好修改'));
      await tester.pumpAndSettle();
      final body = server.sent('PUT /api/transactions/old').single;
      expect(body, containsPair('amount', 350));
      expect(body, containsPair('date', '2026-12-20'));
      expect(body.containsKey('tagIds'), isFalse, reason: '沒動標籤就不送');
      expect(body.containsKey('clientRef'), isFalse);
      expect(find.text('已改好 晚餐 350'), findsOneWidget);
      expect(find.text('復原'), findsNothing);
    });

    testWidgets('改到一半離開要先問', (tester) async {
      phone(tester);
      final result = await openAdd(
        tester,
        FakeServer(),
        TransactionFormScreen(existing: fixtureTxn()),
      );
      await press(tester, '1');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('放棄這次的修改？'), findsOneWidget);
      await tester.tap(find.text('繼續編輯'));
      await tester.pumpAndSettle();
      expect(result.value, 'open');
    });

    testWidgets('轉帳只改金額、日期與備註，帳戶鎖住', (tester) async {
      phone(tester);
      final server = FakeServer();
      await openAdd(
        tester,
        server,
        TransactionFormScreen(
          existing: fixtureTxn({
            'type': 'transfer_out',
            'categoryId': '',
            'accountId': '薪轉戶',
            'toAccountId': '行動支付',
          }),
        ),
      );
      expect(find.text('編輯轉帳'), findsOneWidget);
      expect(find.byTooltip('轉出和轉入對調'), findsNothing);
      await press(tester, '500');
      await tester.tap(find.text('存好修改'));
      await tester.pumpAndSettle();
      final body = server.sent('PUT /api/transactions/old').single;
      expect(body, containsPair('type', 'transfer_out'));
      expect(body, containsPair('accountId', '薪轉戶'));
      expect(body, containsPair('amount', 500));
    });
  });
}
