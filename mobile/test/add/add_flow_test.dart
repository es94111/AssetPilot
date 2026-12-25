// 記一筆的操作：點擊次數、預設值、外幣、轉帳、連續、復原、接續、編輯。
import 'package:assetpilot/ledger_changes.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:assetpilot/ui/preferences.dart';
import 'package:flutter/services.dart';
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

  testWidgets('打開後只要金額、分類、存好：連同打開共三下', (tester) async {
    phone(tester);
    final haptics = recordHaptics(tester);
    final server = FakeServer();
    // 第一下：打開。
    final result = await openAdd(tester, server);
    expect(tester.testTextInput.isVisible, isFalse, reason: '不跳系統鍵盤');
    await press(tester, '120');
    var taps = 1;
    await tester.tap(category('咖啡'));
    taps++;
    await tester.pump();
    await tester.tap(saveButton);
    taps++;
    await tester.pumpAndSettle();

    expect(taps, 3);
    expect(result.value, isTrue);
    expect(find.text('首頁'), findsOneWidget);
    expect(find.text('已記 咖啡 120・今天共 386'), findsOneWidget);
    expect(haptics, ['HapticFeedbackType.successNotification']);
    final body = server.sent(_post).single;
    expect(body, containsPair('amount', 120));
    expect(body, containsPair('categoryId', '咖啡'));
    expect(body, containsPair('accountId', '行動支付'));
    expect(body, containsPair('currency', 'TWD'));
    expect(body, containsPair('date', fixtureToday));
    expect(body['clientRef'], matches(RegExp(r'^[a-f0-9]{32}$')));
  });

  testWidgets('從分類小工具進來：金額、存好，共兩下', (tester) async {
    phone(tester);
    final server = FakeServer();
    await openAdd(
      tester,
      server,
      const TransactionFormScreen(
        initialType: 'expense',
        initialCategoryShortcut: 'transport',
        initialCategory: 'transport',
      ),
    );
    await press(tester, '25');
    await save(tester);
    expect(server.sent(_post).single, containsPair('categoryId', '捷運'));
  });

  testWidgets('還沒讀到分類就能先打金額', (tester) async {
    phone(tester);
    final server = FakeServer();
    await openAdd(tester, server);
    await tester.pumpWidget(const SizedBox());
    server.on = (method, path, _) =>
        path == '/api/categories' ? reply({'error': '忙碌'}, 500) : null;
    // 手上有上次的分類，讀取失敗也能照常記。
    await openAdd(tester, server);
    await press(tester, '1200');
    expect(shownAmount(tester), '1,200');
    expect(category('咖啡'), findsOneWidget);
  });

  testWidgets('沒選分類按存好：提示，不跳對話框，也不送出', (tester) async {
    phone(tester);
    final server = FakeServer();
    await openAdd(tester, server);
    await save(tester);
    expect(find.text('先輸入金額'), findsOneWidget);
    await press(tester, '120');
    await save(tester);
    expect(find.text('選一個分類'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(server.calls, isEmpty);
    await choose(tester, '咖啡');
    expect(find.text('選一個分類'), findsNothing);
  });

  testWidgets('台幣沒有小數點，美元才有', (tester) async {
    phone(tester);
    await openAdd(tester, FakeServer());
    expect(find.bySemanticsLabel('兩個零'), findsOneWidget);
    expect(find.bySemanticsLabel('小數點'), findsNothing);
    await tester.tap(_key('add-currency'));
    await tester.pumpAndSettle();
    await tester.tap(_key('pick-currency-USD'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('小數點'), findsOneWidget);
    await press(tester, '12.5');
    expect(shownAmount(tester), '12.5');
  });

  group('每個分類記住帳戶', () {
    testWidgets('選捷運換成上次用的帳戶，再改回咖啡也換回來', (tester) async {
      phone(tester);
      final server = FakeServer();
      await openAdd(tester, server);
      expect(find.text('行動支付'), findsOneWidget);
      await press(tester, '25');
      await tester.tap(category('捷運'));
      await tester.pump();
      expect(find.text('薪轉戶'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(category('咖啡'));
      await tester.pumpAndSettle();
      expect(find.text('行動支付'), findsOneWidget);
    });

    testWidgets('自己選過帳戶就不再自動換', (tester) async {
      phone(tester);
      await openAdd(tester, FakeServer());
      await tester.tap(_key('add-account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('現金回饋卡').last);
      await tester.pumpAndSettle();
      await choose(tester, '捷運');
      expect(find.text('現金回饋卡'), findsOneWidget);
    });

    testWidgets('上次的帳戶是別的幣別時不自動換，120 不會變成日圓', (tester) async {
      phone(tester);
      final server = FakeServer(
        history: [
          past('咖啡', '2026-12-23'),
          past('點心', '2026-12-22', account: '日幣帳戶'),
        ],
      );
      await openAdd(tester, server);
      await press(tester, '120');
      await choose(tester, '點心');
      await save(tester);
      expect(server.sent(_post).single, containsPair('currency', 'TWD'));
      expect(server.sent(_post).single, containsPair('accountId', '行動支付'));
    });
  });

  testWidgets('手動換到外幣帳戶：幣別跟著換，並可以改回', (tester) async {
    phone(tester);
    final server = FakeServer();
    await openAdd(tester, server);
    await press(tester, '120');
    await tester.tap(_key('add-account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('日幣帳戶'));
    await tester.pumpAndSettle();
    expect(find.text('幣別跟著帳戶改成 JPY 了'), findsOneWidget);
    await tester.tap(find.text('改回 TWD'));
    await tester.pumpAndSettle();
    await choose(tester, '點心');
    await save(tester);
    expect(server.sent(_post).single, containsPair('currency', 'TWD'));
  });

  testWidgets('外幣刷卡：約當台幣、手動匯率與手續費', (tester) async {
    phone(tester);
    final server = FakeServer();
    await openAdd(
      tester,
      server,
      const TransactionFormScreen(initialAccount: '現金回饋卡'),
    );
    await tester.tap(_key('add-currency'));
    await tester.pumpAndSettle();
    await tester.tap(_key('pick-currency-USD'));
    await tester.pumpAndSettle();
    await press(tester, '10');
    await tester.pump();
    expect(find.textContaining('約 NT\$325・匯率 32.5・手續費 1.5%'), findsOneWidget);
    await tester.tap(_key('add-rate'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '0');
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.text('匯率須大於 0'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '31.5');
    await tester.enterText(find.byType(TextField).last, '5');
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    await choose(tester, '咖啡');
    await save(tester);
    final body = server.sent(_post).single;
    expect(body, containsPair('originalAmount', 10));
    expect(body, containsPair('fxRate', 31.5));
    expect(body, containsPair('fxFee', 5));
  });

  group('復原', () {
    Future<FakeServer> saved(WidgetTester tester, FakeServer server) async {
      phone(tester);
      await openAdd(tester, server);
      await press(tester, '120');
      await choose(tester, '咖啡');
      await save(tester);
      return server;
    }

    testWidgets('刪掉剛記的那一筆，成功才說已復原，並請頁面重新讀取', (tester) async {
      final server = await saved(tester, FakeServer());
      final before = ledgerChanges.value;
      await tester.tap(find.text('復原'));
      await tester.pumpAndSettle();
      expect(server.calls.last, 'DELETE /api/transactions/new-1');
      expect(find.text('已復原 咖啡 120'), findsOneWidget);
      expect(ledgerChanges.value, before + 1);
    });

    testWidgets('沒刪成功時不能說已復原', (tester) async {
      await saved(
        tester,
        FakeServer(
          on: (method, _, _) =>
              method == 'DELETE' ? reply({'error': '忙碌'}, 503) : null,
        ),
      );
      final before = ledgerChanges.value;
      await tester.tap(find.text('復原'));
      await tester.pumpAndSettle();
      expect(find.textContaining('已復原'), findsNothing);
      expect(find.textContaining('沒有復原成功'), findsOneWidget);
      // 503 可能其實已經刪掉，畫面要重讀才會是對的。
      expect(ledgerChanges.value, before + 1);
    });
  });

  testWidgets('隱藏金額時，提示不寫金額', (tester) async {
    phone(tester);
    await setAmountsHidden(true);
    await openAdd(tester, FakeServer());
    await press(tester, '120');
    await choose(tester, '咖啡');
    await save(tester);
    expect(find.text('已記 咖啡'), findsOneWidget);
  });

  testWidgets('連續：不關閉、清掉每筆不同的內容、每筆用新的識別碼', (tester) async {
    phone(tester);
    final server = FakeServer();
    final result = await openAdd(tester, server);
    await tester.tap(_key('add-continuous'));
    await tester.pump();
    for (final amount in ['120', '80']) {
      await press(tester, amount);
      await choose(tester, '咖啡');
      await save(tester);
    }
    expect(result.value, 'open');
    expect(find.text('已記 2 筆・200'), findsOneWidget);
    expect(find.text('已記 咖啡 80・今天共 466'), findsOneWidget);
    expect(shownAmount(tester), '0');
    final sent = server.sent(_post);
    expect(sent.map((b) => b['clientRef']).toSet(), hasLength(2));

    await tester.tap(find.text('復原'));
    await tester.pumpAndSettle();
    expect(server.calls.last, 'DELETE /api/transactions/new-2');
    expect(find.text('已記 1 筆・120'), findsOneWidget);

    await tester.tap(find.byTooltip('關閉').first);
    await tester.pumpAndSettle();
    expect(result.value, isTrue, reason: '原本的頁面要重新讀取');
  });

  testWidgets('沒存就關閉，下次可以接續；不接續就不會填進去', (tester) async {
    phone(tester);
    final server = FakeServer();
    final result = await openAdd(tester, server);
    await press(tester, '85+35');
    await choose(tester, '點心');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(result.value, isNull);

    await openAdd(tester, server);
    expect(shownAmount(tester), '0');
    expect(find.text('上次還沒存：點心 120'), findsOneWidget);
    await tester.tap(find.text('接續'));
    await tester.pumpAndSettle();
    expect(shownAmount(tester), '120');
    await save(tester);
    expect(server.sent(_post).single, containsPair('categoryId', '點心'));

    await openAdd(tester, server);
    expect(find.textContaining('上次還沒存'), findsNothing);
  });

  testWidgets('更多：標籤與不計入統計變成看得到的小標籤，並送出', (tester) async {
    phone(tester);
    final server = FakeServer();
    await openAdd(tester, server);
    await press(tester, '120');
    await choose(tester, '咖啡');
    await tester.tap(_key('add-tags'));
    await tester.pumpAndSettle();
    expect(find.text('舊標籤'), findsNothing, reason: '停用的不能再加');
    await tester.tap(_key('pick-tag-t1'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(200, 40));
    await tester.pumpAndSettle();
    expect(_key('add-tag-t1'), findsOneWidget);
    await tester.ensureVisible(_key('add-more'));
    await tester.tap(_key('add-more'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('不計入統計'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(200, 40));
    await tester.pumpAndSettle();
    expect(_key('add-excluded'), findsOneWidget);
    await save(tester);
    final body = server.sent(_post).single;
    expect(body['tagIds'], ['t1']);
    expect(body['excludeFromStats'], isTrue);
    expect(find.text('已記 咖啡 120'), findsOneWidget, reason: '不計入就不算今天');
  });

  testWidgets('全部分類：搜尋得到子分類、父分類與以前的店名', (tester) async {
    phone(tester);
    await openAdd(tester, FakeServer());
    await tester.tap(find.bySemanticsLabel('全部分類'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('交通').last);
    await tester.pumpAndSettle();
    expect(_key('pick-category-加油'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '路易莎');
    await tester.pumpAndSettle();
    expect(find.text('記過「路易莎」'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '購物');
    await tester.pumpAndSettle();
    await tester.tap(_key('pick-category-衣服'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Text>(
            find.descendant(of: category('衣服'), matching: find.text('衣服')),
          )
          .style!
          .fontWeight,
      FontWeight.w700,
    );
  });

  testWidgets('接實體鍵盤時可以直接打', (tester) async {
    phone(tester);
    final server = FakeServer();
    await openAdd(tester, server);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit7);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
    await tester.pump();
    expect(shownAmount(tester), '75');
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    expect(shownAmount(tester), '7');
  });
}
