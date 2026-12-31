// 沒有點信的人：打開 App 在首頁看到邀請，按加入就換到那本帳的首頁，馬上記得了一筆。
// 收起來過的到了別的分頁也不跳任何東西。
import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/ledger_invites.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/ledger_screen.dart';
import 'package:assetpilot/screens/more_screen.dart';
import 'package:assetpilot/screens/settings/invite_card.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../link_fixture.dart';
import 'invite_answers.dart';

void main() {
  testWidgets('首頁加入帳本，看說明，記一筆，再換回個人帳本', (tester) async {
    final app = LinkedApp(tester), api = ApiClient.instance;
    final server = app.server;
    final haptics = <Object?>[];
    // 新的共用帳本有預設的分類和「現金」帳戶。
    server
      ..invites = [
        inviteRow(),
        inviteRow(id: 'inv2', ledger: '登山社', role: 'viewer'),
      ]
      ..others['/api/accounts'] = ((_) => [
        {'id': 'cash', 'name': '現金', 'currency': 'TWD', 'category': 'cash'},
      ])
      ..others['/api/categories'] = ((_) => [
        {'id': 'food', 'name': '餐飲', 'type': 'expense', 'isParent': true},
        {'id': 'lunch', 'name': '午餐', 'type': 'expense', 'parentId': 'food'},
      ])
      ..others['/api/transactions'] = ((r) => r.method == 'POST'
          ? {'id': 'new'}
          : {'data': <Object>[], 'totalPages': 0});
    await app.open(login: true);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method.startsWith('Haptic')) haptics.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final home = find.byType(DashboardScreen);
    final welcome = find.text('你加入「我們家」了');
    Future<void> tap(Object what) async {
      final target = what is Finder ? what : find.text('$what');
      if (target.hitTestable().evaluate().isEmpty) {
        // 捲到中間，才不會被首頁固定的頂欄蓋住。
        await Scrollable.ensureVisible(tester.element(target), alignment: .5);
        await app.settle();
      }
      await tester.tap(target);
      await app.settle();
    }

    expect(find.byType(InviteCard), findsOneWidget);
    server.requests.clear();
    await tap('加入帳本');

    // 換到那本帳的首頁，上面說明一次；另一份邀請收在待處理。
    expect(api.activeLedgerId, 'joined-inv1');
    expect(home, findsOneWidget);
    expect(welcome, findsOneWidget);
    expect(find.textContaining('現在記的帳會放進這本，大家都看得到'), findsOneWidget);
    expect(find.byType(InviteCard), findsNothing);
    expect(find.text('「登山社」的邀請還沒回覆'), findsOneWidget);
    expect(haptics, ['HapticFeedbackType.successNotification']);
    expect(app.navigator.canPop(), isFalse);
    final reads = server.to('/api/home').toList();
    expect(reads, isNotEmpty);
    for (final read in reads) {
      expect(read.headers[ApiClient.ledgerHeader], 'joined-inv1');
    }

    // 直接打 120、點午餐、存好：送出一筆，記到剛加入的那本。
    await tap(
      find.descendant(
        of: find.ancestor(of: welcome, matching: find.byType(ApCard)),
        matching: find.text('記一筆'),
      ),
    );
    expect(find.byType(TransactionFormScreen), findsOneWidget);
    expect(find.text('記到我們家'), findsOneWidget);
    for (final key in ['1', '2', '0']) {
      await tester.tap(find.bySemanticsLabel(key).last);
    }
    await tester.pump();
    await tap(find.byKey(const ValueKey('add-category-lunch')));
    await tap(find.byKey(const ValueKey('add-save')));
    final saved = server.to('/api/transactions', 'POST').single;
    expect(saved.headers[ApiClient.ledgerHeader], 'joined-inv1');
    expect(jsonDecode(saved.body), containsPair('amount', 120));
    expect(jsonDecode(saved.body), containsPair('categoryId', 'lunch'));
    expect(jsonDecode(saved.body), containsPair('accountId', 'cash'));
    expect(welcome, findsNothing, reason: '按了任何一顆都算看過了');

    // 人在別的分頁：不跳任何東西，切換時順便重讀。
    await tester.pump(const Duration(seconds: 10));
    server.requests.clear();
    server.invites = [inviteRow(id: 'inv3', ledger: '旅行'), ...server.invites];
    await tap(find.text('更多').last);
    await LedgerInvites.instance.refresh(force: true);
    await app.settle();
    expect(find.byType(MoreScreen), findsOneWidget);
    expect(find.byType(InviteCard), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(Dialog), findsNothing);
    await tap(find.text('首頁').last);
    expect(find.textContaining('邀請你一起記「旅行」'), findsOneWidget);

    // 加入只能看的那一本：說只能看，沒有記帳的按鈕。
    await tap('還有 1 個邀請');
    expect(find.byType(LedgerScreen), findsOneWidget);
    final club = find.ancestor(
      of: find.textContaining('邀請你一起記「登山社」'),
      matching: find.byType(InviteCard),
    );
    await tap(find.descendant(of: club, matching: find.text('加入帳本')));
    expect(
      (api.activeLedgerId, api.activeLedgerReadOnly),
      ('joined-inv2', true),
    );
    expect(app.count(LedgerScreen), 0);
    expect(find.text('你加入「登山社」了'), findsOneWidget);
    expect(find.textContaining('不能新增或修改'), findsOneWidget);
    expect(find.widgetWithText(ApButton, '記一筆'), findsNothing);

    // 看有誰：直接是那本帳的成員，不用再點一次。
    server.others['/api/ledgers/joined-inv2/members'] = (_) => {
      'members': [
        {
          'id': 'u9',
          'email': 'shan@example.com',
          'displayName': '阿山',
          'role': 'owner',
        },
        {
          'id': 'evan',
          'email': 'evan@example.com',
          'displayName': 'Evan',
          'role': 'viewer',
        },
      ],
    };
    await tap('看有誰');
    expect(find.text('阿山'), findsOneWidget);
    expect(find.text('Evan（你）'), findsOneWidget);
    await tester.pageBack();
    await app.settle();
    expect(find.text('你加入「登山社」了'), findsNothing);

    // 再加入一次（例如另一台手機已經加入過）：換到個人帳本的按鈕。
    await tap(
      find.descendant(of: find.byType(InviteCard), matching: find.text('加入帳本')),
    );
    expect(find.text('你加入「旅行」了'), findsOneWidget);
    await tap('換到個人帳本');
    expect(api.isPersonalLedger, isTrue);
    expect(find.text('你加入「旅行」了'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });
}
