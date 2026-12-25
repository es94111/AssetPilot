// 記錄還款：先看欠款、分到每張卡、扣完剩多少，以及不會記成兩筆。
import 'dart:async';
import 'dart:convert';

import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/accounts/repay_parts.dart';
import 'package:assetpilot/screens/accounts/repay_result.dart';
import 'package:assetpilot/screens/accounts/repay_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart' show loadAppFonts;
import 'fixture.dart';

const _path = '/api/accounts/credit-card-repayment';

void main() {
  setUpAll(loadAppFonts);

  final save = find.byKey(const ValueKey('add-save'));
  final check = find.byKey(const ValueKey('repay-check'));

  Future<void> open(
    WidgetTester tester,
    AccountServer server, [
    String? start,
  ]) async {
    final accounts = [for (final row in server.accounts) Account.fromJson(row)];
    await show(
      tester,
      server,
      RepayScreen(
        accounts: accounts,
        start: accounts.where((a) => a.id == start).firstOrNull,
      ),
      size: const Size(420, 1100),
    );
    server.requests.clear();
  }

  Future<void> type(WidgetTester tester, String keys) async {
    for (final key in keys.split('')) {
      await tester.tap(find.text(key).last);
      await tester.pump();
    }
  }

  String amount(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const ValueKey('repay-amount'))).data!;

  String content(WidgetTester tester) =>
      wordsIn(tester, find.byType(RepayContent)).join('|');

  String payer(WidgetTester tester) =>
      wordsIn(tester, find.byKey(const ValueKey('repay-payer'))).join('|');

  testWidgets('打開先看到每張卡的欠款與帳戶現在有多少', (tester) async {
    await open(tester, AccountServer());
    expect(find.text('15,218'), findsOneWidget);
    expect(content(tester), contains('現金回饋卡|12,450|目前欠款'));
    expect(content(tester), contains('旅行卡|US\$86.50|目前欠款'));
    expect(payer(tester), '薪轉戶|從這裡扣|186,400|現在有');
    expect(find.text('這裡只記帳，不會真的付款'), findsOneWidget);
  });

  testWidgets('填了金額：每張卡還多少、還完剩多少，外幣寫兩邊，帳戶扣完剩多少', (tester) async {
    await open(tester, AccountServer());
    await type(tester, '5000');
    expect(content(tester), contains('現金回饋卡|還 4,091|8,359|還完還欠'));
    expect(content(tester), contains('旅行卡|還 US\$28.41，扣 909|US\$58.09|還完還欠'));
    expect(payer(tester), '薪轉戶|從這裡扣|181,400|扣完剩');
  });

  testWidgets('全部寫出數字，按了就填好，再多就是多繳', (tester) async {
    await open(tester, AccountServer());
    await press(tester, find.text('全部 15,218'));
    expect(amount(tester), '15,218');
    expect(content(tester), contains('現金回饋卡|還 12,450|0|還清了'));
    // 選取中，直接打新的金額。
    await type(tester, '20000');
    expect(amount(tester), '20,000');
    expect(content(tester), contains('還完多繳'));
  });

  testWidgets('餘額不夠會提醒，但仍能記', (tester) async {
    final server = AccountServer();
    server.byId('bank')['balance'] = 1000;
    await open(tester, server);
    await type(tester, '5000');
    expect(payer(tester), '薪轉戶|從這裡扣|−4,000|餘額不夠');
    await press(tester, save);
    expect(find.byType(RepayResult), findsOneWidget);
  });

  testWidgets('金額太少時說明至少多少，不能送', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    await type(tester, '1');
    expect(find.text('至少要 2，每張卡才分得到'), findsOneWidget);
    await tester.tap(save, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(server.writes, isEmpty);
  });

  testWidgets('沒填金額先說明，不送出', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    await press(tester, save);
    expect(server.writes, isEmpty);
    expect(find.text('這次還'), findsNothing);
  });

  testWidgets('記好後寫出伺服器實際分到每張卡的金額', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    await type(tester, '5000');
    await press(tester, save);
    expect(bodyOf(server.to('POST', _path).single), {
      'fromAccountId': 'bank',
      'date': '2026-12-24',
      'totalAmount': 5000,
      'clientRef': matches(RegExp(r'^[0-9a-f]{32}$')),
    });
    final words = wordsIn(tester, find.byType(RepayResult)).join('|');
    expect(words, contains('還款記好了'));
    expect(words, contains('12/24 從「薪轉戶」扣|NT\$ 5,000'));
    expect(words, contains('現金回饋卡|還 4,091|8,359|目前欠款'));
    expect(words, contains('旅行卡|還 US\$28.41，扣 909|US\$58.09|目前欠款'));
  });

  testWidgets('接實體鍵盤也能打，可以算式', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    for (final key in [
      LogicalKeyboardKey.digit9,
      LogicalKeyboardKey.digit0,
      LogicalKeyboardKey.digit0,
    ]) {
      await tester.sendKeyEvent(key);
    }
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('加'));
    await type(tester, '100');
    expect(amount(tester), '1,000');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(bodyOf(server.to('POST', _path).single)['totalAmount'], 1000);
  });

  testWidgets('記到了但回應沒送到：查到那一筆就算記好', (tester) async {
    final server = AccountServer()..loseReply.add('POST $_path');
    await open(tester, server);
    await type(tester, '5000');
    await press(tester, save);
    await wait(tester);
    expect(server.to('POST', _path), hasLength(1));
    expect(find.byType(RepayResult), findsOneWidget);
    // 事後確認到的不知道還剩多少，不能編。
    final words = wordsIn(tester, find.byType(RepayResult)).join('|');
    expect(words, contains('現金回饋卡|還 4,091'));
    expect(words, isNot(contains('目前欠款')));
  });

  testWidgets('查不到結果：鎖住金額只能確認，離開前要問', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    var broken = false;
    server.override = (r) {
      if (r.method == 'POST') broken = true;
      return broken ? reply({'error': 'timeout'}, 504) : null;
    };
    await type(tester, '5000');
    await press(tester, save);
    await wait(tester);
    expect(find.textContaining('不確定有沒有記到'), findsOneWidget);
    expect(save, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit9);
    await tester.pump();
    expect(amount(tester), '5,000');
    await press(tester, check);
    await wait(tester);
    expect(server.to('POST', _path), hasLength(1));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('還不確定有沒有存到，要離開嗎？'), findsOneWidget);
    await press(tester, find.text('留在這裡'));

    server.override = null;
    await press(tester, check);
    await wait(tester, 2);
    expect(find.text('沒有記到，金額還留著，可以再試一次。'), findsOneWidget);
    expect(server.to('POST', _path), hasLength(1));
    await press(tester, save);
    expect(server.to('POST', _path), hasLength(2));
    expect(find.byType(RepayResult), findsOneWidget);
  });

  testWidgets('伺服器晚一點才記好：再按一次不會變成兩筆', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    http.Request? held;
    server.override = (r) {
      if (r.method != 'POST') return null;
      held = r;
      return reply({'error': 'timeout'}, 504);
    };
    await type(tester, '5000');
    await press(tester, save);
    await wait(tester);
    expect(find.textContaining('沒有記到'), findsOneWidget);
    server.override = null;
    server.apply(held!);
    await press(tester, save);
    await wait(tester, 2);
    expect(server.to('POST', _path), hasLength(1));
    expect(server.summaries, hasLength(1));
    expect(find.byType(RepayResult), findsOneWidget);
  });

  testWidgets('識別碼：同一份內容用同一個，改過換新的，改回來又是原本那個', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    server.override = (r) =>
        r.method == 'POST' ? reply({'error': '帳戶不能用'}, 400) : null;
    await type(tester, '500');
    await press(tester, save);
    await press(tester, save);
    await type(tester, '0');
    await press(tester, save);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    await press(tester, save);
    final [a, b, c, d] = [
      for (final r in server.to('POST', _path)) bodyOf(r)['clientRef'],
    ];
    expect(a, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect([b, d], [a, a]);
    expect(c, isNot(a));
  });

  testWidgets('伺服器說以前就記過：算記好，不寫當時的舊餘額', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    server.override = (r) {
      if (r.method != 'POST') return null;
      server.override = null;
      final first = jsonDecode(utf8.decode(server.apply(r).bodyBytes));
      return reply({...first as Map<String, dynamic>, 'inserted': false});
    };
    await type(tester, '5000');
    await press(tester, save);
    final words = wordsIn(tester, find.byType(RepayResult)).join('|');
    expect(words, contains('現金回饋卡|還 4,091'));
    expect(words, isNot(contains('目前欠款')));
    expect(server.summaries, hasLength(1));
  });

  testWidgets('舊的伺服器不認得識別碼：照樣記好，寫出還完的餘額', (tester) async {
    final server = AccountServer()..oldRepay = true;
    await open(tester, server);
    await type(tester, '5000');
    await press(tester, save);
    final words = wordsIn(tester, find.byType(RepayResult)).join('|');
    expect(words, contains('目前欠款'));
    expect(server.summaries, hasLength(1));
  });

  testWidgets('當天已經有一筆一樣的還款，仍然能再記一筆', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    for (var i = 0; i < 2; i++) {
      await open(tester, server);
      await type(tester, '500');
      await press(tester, save);
      expect(find.byType(RepayResult), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
    expect(server.summaries, hasLength(2));
  });

  testWidgets('連按兩下只送一次', (tester) async {
    final server = AccountServer();
    final gate = Completer<void>();
    server.hold = (r) => r.method == 'POST' ? gate.future : null;
    await open(tester, server);
    await type(tester, '5000');
    await tester.tap(save);
    await tester.pump();
    await tester.tap(save, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 100));
    gate.complete();
    await wait(tester, 2);
    expect(server.to('POST', _path), hasLength(1));
  });

  testWidgets('伺服器說不行時留著金額', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    server.override = (r) =>
        r.method == 'POST' ? reply({'message': '還款金額不可超過餘額'}, 422) : null;
    await type(tester, '5000');
    await press(tester, save);
    await wait(tester, 2);
    expect(find.text('還款金額不可超過餘額'), findsOneWidget);
    expect(amount(tester), '5,000');
  });

  testWidgets('送出前欠款變了：先不送，看過新的數字再按一次', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    await type(tester, '1000');
    server.byId('card')['balance'] = -100;
    await press(tester, save);
    expect(server.writes, isEmpty);
    expect(find.textContaining('欠款剛才變了'), findsOneWidget);
    expect(amount(tester), '1,000');
    expect(find.text('2,868'), findsOneWidget);
    await press(tester, save);
    expect(server.to('POST', _path), hasLength(1));
  });

  testWidgets('剛才在別的地方還清了：說明，不會再記一筆', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    await type(tester, '5000');
    server.byId('card')['balance'] = 0;
    server.byId('trip')['balance'] = 0;
    await press(tester, save);
    await wait(tester, 2);
    expect(server.writes, isEmpty);
    expect(find.text('目前沒有要還的卡'), findsOneWidget);
    expect(find.textContaining('已經還清了'), findsOneWidget);
  });

  testWidgets('比欠款多時先問，取消就不送', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    await type(tester, '20000');
    await press(tester, save);
    expect(find.text('會多繳 4,782，確定嗎？'), findsOneWidget);
    await press(tester, find.text('取消'));
    expect(server.writes, isEmpty);
    await press(tester, save);
    await press(tester, find.text('存好還款').last);
    expect(server.to('POST', _path), hasLength(1));
    expect(find.byType(RepayResult), findsOneWidget);
  });

  testWidgets('全部還清剛好等於欠款，不用再問', (tester) async {
    final server = AccountServer();
    await open(tester, server);
    await press(tester, find.text('全部 15,218'));
    await press(tester, save);
    expect(find.byType(RepayResult), findsOneWidget);
  });
}
