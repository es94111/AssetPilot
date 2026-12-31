// 首頁的邀請：沒有點信，登入就看得到。卡片、收起後的一列、鈴鐺、切換帳本，以及誰加入了。
import 'dart:async';
import 'dart:io' show SocketException;

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/ledger_invites.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/ledger_screen.dart';
import 'package:assetpilot/screens/settings/invite_card.dart';
import 'package:assetpilot/screens/settings/invite_note.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../home/fixture.dart';
import 'invite_answers.dart';

void main() {
  final api = ApiClient.instance, invites = LedgerInvites.instance;
  late FakeHomeServer server;
  late DateTime now;

  /// 沒有被任何按鈕收下的點擊。
  var strayTaps = 0;

  const accept = '/api/ledgers/invitations/accept';
  const decline = '/api/ledgers/invitations/decline';

  setUp(() async {
    // 帳本在台灣，現在是 2026/12/24 14:32。
    now = DateTime.utc(2026, 12, 24, 6, 32);
    LedgerClock.reset();
    LedgerClock.overrideUtcNow = () => now;
    addTearDown(() {
      LedgerClock.overrideUtcNow = null;
      LedgerClock.reset();
    });
    server = FakeHomeServer()..install();
    server.books = [
      {'id': 'personal:me', 'name': '', 'isPersonal': true, 'role': 'owner'},
      {'id': 'trip', 'name': '環島', 'isShared': true, 'role': 'owner'},
    ];
    await api.setActiveLedgerId('personal:me');
  });

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(393, 2600),
    double text = 1,
    bool still = false,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: buildAssetPilotTheme(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(text),
            disableAnimations: still,
          ),
          child: ApMotionScope(child: child!),
        ),
        home: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => strayTaps++,
          child: DashboardScreen(
            preferenceUserId: 'demo',
            onLedgerChanged: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Object what) async {
    final target = what is Finder ? what : find.text('$what');
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  /// 提示訊息停留的時間過了。
  Future<void> quiet(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  }

  final card = find.byType(InviteCard);
  Finder inCard(String text) => find.descendant(
    of: card,
    matching: find.textContaining(text, findRichText: true),
  );
  double top(WidgetTester tester, Finder what) => tester.getTopLeft(what).dy;
  final bell = find.byWidgetPredicate(
    (w) => w is ApIconButton && w.icon == ApIcons.bell,
  );
  int badge(WidgetTester tester) => tester.widget<ApIconButton>(bell).badge;
  final sheet = find.byType(ApSheet);
  Finder inSheet(String text) =>
      find.descendant(of: sheet, matching: find.textContaining(text));

  testWidgets('A1 天空下面第一張卡：誰、哪一本、能做什麼、會露出什麼、何時到期', (tester) async {
    server.invites = [inviteRow()];
    await open(tester);
    expect(inCard('小華 邀請你一起記「我們家」'), findsOneWidget);
    expect(inCard('hua@example.com'), findsOneWidget);
    expect(inCard('加入後，你可以記帳和修改。'), findsOneWidget);
    expect(inCard('會看到你的名字和信箱'), findsOneWidget);
    expect(inCard('12 月 30 日 14:32 到期'), findsOneWidget);
    for (final button in ['加入帳本', '晚點再說', '拒絕']) {
      expect(inCard(button), findsOneWidget, reason: button);
    }
    expect(inCard('還有'), findsNothing);
    expect(top(tester, card), lessThan(top(tester, find.text('本月結餘'))));
    expect(badge(tester), 7, reason: '原本的 6 件加上一份邀請');
    expect(find.textContaining('邀請還沒回覆'), findsNothing, reason: '不重複說');
  });

  testWidgets('A1 只能看的邀請寫清楚不能新增；沒有名字的人寫信箱，只寫一次', (tester) async {
    server.invites = [inviteRow(role: 'viewer', inviter: '')];
    await open(tester);
    expect(inCard('hua@example.com 邀請你一起記「我們家」'), findsOneWidget);
    expect(inCard('hua@example.com'), findsOneWidget);
    expect(inCard('加入後，你只能看，不能新增或修改。'), findsOneWidget);
  });

  testWidgets('A1 正在用只能看的帳本、斷線、還沒有帳的新帳號，都看得到', (tester) async {
    server.invites = [inviteRow()];
    server.books = [
      {'id': 'club', 'name': '登山社', 'isShared': true, 'role': 'viewer'},
    ];
    await api.setActiveLedgerId('club', readOnly: true);
    await open(tester);
    expect(card, findsOneWidget);
    expect(badge(tester), 1, reason: '檢視者改不了其他的');

    await api.setActiveLedgerId('personal:me');
    server.broken.add('/api/home');
    await open(tester);
    expect(card, findsOneWidget);

    server.broken.clear();
    server.home
      ..['income'] = 0
      ..['expense'] = 0
      ..['net'] = 0
      ..['budget'] = null
      ..['previous'] = null
      ..['recent'] = <Object>[]
      ..['upcoming'] = {'items': <Object>[]}
      ..['netWorth'] = {'total': 0, 'cash': 0, 'stocks': 0, 'debt': 0}
      ..['todo'] = <String, Object?>{};
    await open(tester);
    expect(top(tester, card), lessThan(top(tester, find.text('先記一筆今天花的錢'))));
    await tap(tester, '晚點再說');
    expect(find.text('「我們家」的邀請還沒回覆'), findsOneWidget);
  });

  testWidgets('A2 A3 兩份以上只展開最新的，晚點再說一次收起全部', (tester) async {
    server.invites = [
      inviteRow(),
      inviteRow(id: 'inv2', ledger: '登山社', inviter: '阿山'),
      inviteRow(id: 'inv3', ledger: '旅行'),
    ];
    server.home['todo'] = <String, Object?>{};
    await open(tester);
    expect(card, findsOneWidget);
    expect(inCard('「我們家」'), findsOneWidget);
    expect(badge(tester), 3);
    await tap(tester, '還有 2 個邀請');
    expect(find.byType(LedgerScreen), findsOneWidget);
    expect(card, findsNWidgets(3));
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tap(tester, '晚點再說');
    expect(card, findsNothing);
    expect(find.text('邀請還留著，在「待處理」裡找得到'), findsOneWidget);
    expect(badge(tester), 3, reason: '回覆以前一直算在鈴鐺裡');
    // 重新打開也還收著。
    await quiet(tester);
    await open(tester);
    expect(card, findsNothing);
    await tap(tester, '3 個帳本邀請還沒回覆');
    expect(find.byType(LedgerScreen), findsOneWidget);
    expect(card, findsNWidgets(3), reason: '帳本與成員最上面一直都在');
  });

  testWidgets('A3 收起後排在餘額不夠的後面、固定收支的前面，圖示不用警告的顏色', (tester) async {
    server.invites = [inviteRow()];
    final todo = server.home['todo'] = <String, Object?>{
      'invoices': 6,
      'uncategorized': 3,
      'recurring': 1,
      'shortfall': {'date': '2027-01-05', 'balance': -3200},
    };
    await open(tester);
    expect(find.text('還有 3 件'), findsOneWidget);
    await tap(tester, '晚點再說');
    expect(find.text('1/5 帳戶餘額可能不夠'), findsOneWidget);
    expect(find.text('還有 4 件'), findsOneWidget);

    todo['shortfall'] = null;
    await open(tester);
    expect(find.text('「我們家」的邀請還沒回覆'), findsOneWidget);
    expect(find.text('還有 3 件'), findsOneWidget);
    final icon = tester.widget<Icon>(find.byIcon(ApIcons.mail));
    expect(icon.color, tester.element(find.byIcon(ApIcons.mail)).ap.text2);
  });

  testWidgets('A4 到期時間：今天、明天直接寫，跨年不寫年份', (tester) async {
    for (final (left, words) in const [
      (Duration(hours: 3), '今天 17:32 之後就不能用'),
      (Duration(hours: 20), '明天 10:32 之後就不能用'),
      (Duration(days: 6, hours: 18, minutes: 28), '12 月 31 日 09:00 到期'),
    ]) {
      server.invites = [inviteRow(left: left)];
      invites.clear();
      await open(tester);
      expect(inCard(words), findsOneWidget);
    }
    now = DateTime.utc(2026, 12, 30, 6, 32);
    server.invites = [inviteRow()];
    invites.clear();
    await open(tester);
    expect(inCard('1 月 5 日 14:32 到期'), findsOneWidget);
    expect(inCard('2027'), findsNothing);
  });

  testWidgets('A4 剩不到一天：畫面開著也會自己再展開一次', (tester) async {
    server.invites = [inviteRow(left: const Duration(days: 1, minutes: 5))];
    await open(tester);
    expect(inCard('明天 14:37 到期'), findsOneWidget);
    await tap(tester, '晚點再說');
    await quiet(tester);
    expect(card, findsNothing);
    now = now.add(const Duration(minutes: 5));
    await tester.pump(const Duration(minutes: 5));
    await tester.pumpAndSettle();
    expect(inCard('快到期了，明天 14:37 之後就不能用。'), findsOneWidget);
    await tap(tester, '晚點再說');
    await quiet(tester);
    now = now.add(const Duration(days: 1));
    await tester.pump(const Duration(days: 1));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(find.textContaining('邀請還沒回覆'), findsNothing, reason: '到期了');
  });

  testWidgets('A5 拒絕：先說會怎樣，反悔就留著；做了以後消失', (tester) async {
    server.invites = [inviteRow()];
    await open(tester);
    await tap(tester, '拒絕');
    expect(find.text('拒絕這個邀請？'), findsOneWidget);
    for (final text in ['邀請會從你這裡消失，也不會再提醒', '對方會看到你選擇不加入', '改變主意的話，請對方再邀請一次']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await tap(tester, '先不要');
    expect(card, findsOneWidget);
    expect(server.to(decline, 'POST'), isEmpty);

    // 沒收到回應：留著，說不確定。
    server.others[decline] = (_) => throw const SocketException('lost');
    await tap(tester, '拒絕');
    await tap(tester, '拒絕邀請');
    expect(find.textContaining('不確定有沒有拒絕'), findsOneWidget);
    server.others.remove(decline);
    await tap(tester, '拒絕邀請');
    expect(find.text('已拒絕「我們家」的邀請'), findsOneWidget);
    expect(card, findsNothing);
    expect(badge(tester), 6);
  });

  testWidgets('A6 鈴鐺的清單第一列、切換帳本的面板都有，點了去帳本與成員', (tester) async {
    server.invites = [inviteRow()];
    // 主畫面會先讀好帳本清單，有第二本才打得開切換的面板。
    await tester.runAsync(api.ledgers);
    await open(tester);
    await tap(tester, bell);
    expect(inSheet('小華 邀請你一起記「我們家」'), findsOneWidget);
    expect(inSheet('還沒回覆，12 月 30 日 14:32 到期'), findsOneWidget);
    expect(
      top(tester, inSheet('小華 邀請你')),
      lessThan(top(tester, inSheet('張發票待確認'))),
    );
    await tap(tester, inSheet('小華 邀請你'));
    expect(find.byType(LedgerScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tap(tester, '個人帳本');
    expect(inSheet('小華 邀請你一起記「我們家」'), findsOneWidget);
    expect(
      top(tester, inSheet('環島')),
      lessThan(top(tester, inSheet('小華 邀請你'))),
    );
    server.invites = [inviteRow(), inviteRow(id: 'inv2', ledger: '登山社')];
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tap(tester, '個人帳本');
    expect(inSheet('2 個帳本邀請還沒回覆'), findsOneWidget);
    expect(inSheet('我們家、登山社'), findsOneWidget);
    await tap(tester, inSheet('2 個帳本邀請'));
    expect(find.byType(LedgerScreen), findsOneWidget);
  });

  testWidgets('A6 首頁還沒讀到時按鈴鐺，邀請照樣列出來', (tester) async {
    server
      ..broken.add('/api/home')
      ..invites = [inviteRow()];
    await open(tester);
    await tap(tester, bell);
    expect(inSheet('小華 邀請你一起記「我們家」'), findsOneWidget);
    expect(inSheet('這一塊暫時讀不到'), findsOneWidget);
  });

  testWidgets('A7 正在記一筆時邀請進來：什麼都不跳，關掉表單才看到', (tester) async {
    await open(tester);
    final add = find.widgetWithText(ApButton, '記一筆');
    server.home['recent'] = <Object>[];
    await open(tester);
    await tap(tester, add);
    final form = find.byType(TransactionFormScreen);
    await tester.tap(find.bySemanticsLabel('7').last);
    await tester.pump();
    final state = tester.state(form);
    final focus = FocusManager.instance.primaryFocus;

    server.invites = [inviteRow()];
    await invites.refresh(force: true);
    await tester.pumpAndSettle();
    expect(tester.state(form), same(state));
    expect(FocusManager.instance.primaryFocus, same(focus));
    expect(card, findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(Dialog), findsNothing);
    Navigator.of(tester.element(form)).pop();
    await tester.pumpAndSettle();
    expect(card, findsOneWidget);
  });

  testWidgets('A8 沒有網路：讀到過的留著，按加入說什麼都沒有改；沒讀到過就不顯示', (tester) async {
    server.invites = [inviteRow()];
    await open(tester);
    server.down = true;
    ConnectivityService.instance.isOnline.value = false;
    unawaited(invites.refresh(force: true));
    await tester.pump(const Duration(seconds: 3)); // 斷線會自己重試一次
    await tester.pumpAndSettle();
    expect(card, findsOneWidget);
    await tap(tester, '加入帳本');
    expect(inCard('現在沒有網路，什麼都沒有改'), findsOneWidget);
    expect(api.activeLedgerId, 'personal:me');

    invites.clear();
    await open(tester);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(find.textContaining('邀請'), findsNothing, reason: '也不報錯');
  });

  testWidgets('A9 按了加入沒收到回應：留著再按一次，已經加入就直接進去', (tester) async {
    server.invites = [inviteRow()];
    await open(tester);
    // 伺服器其實做完了，回應不見。
    server.others[accept] = (_) {
      server.invites = [];
      throw const SocketException('lost');
    };
    await tap(tester, '加入帳本');
    expect(inCard('不確定有沒有加入'), findsOneWidget);
    await invites.refresh(force: true);
    await tester.pumpAndSettle();
    expect(card, findsOneWidget, reason: '清單裡沒有了也要留著');
    server.others[accept] = (_) => {
      'ledgerId': 'home',
      'ledgerName': '我們家',
      'role': 'editor',
      'accepted': true,
    };
    await tap(tester, '加入帳本');
    expect(api.activeLedgerId, 'home');
    expect(card, findsNothing);
  });

  testWidgets('按了加入才發現已經被收回：原因留在原地，看過才收起來', (tester) async {
    server.invites = [inviteRow()];
    await open(tester);
    server.invites = [];
    await tap(tester, '加入帳本');
    expect(find.text('這個邀請不能用了'), findsOneWidget);
    expect(find.text('加入帳本'), findsNothing);
    await invites.refresh(force: true);
    await tester.pumpAndSettle();
    expect(find.text('這個邀請不能用了'), findsOneWidget);
    await tap(tester, '知道了');
    expect(find.text('這個邀請不能用了'), findsNothing);
    expect(invites.count, 0);
    expect(api.activeLedgerId, 'personal:me');
  });

  testWidgets('還沒證明信箱：說怎麼證明，不說是誰；收起來後在待處理和鈴鐺裡', (tester) async {
    final title = trKey('uiLedgersJoinUnverifiedTitle');
    server.unverified = 2;
    server.home['todo'] = <String, Object?>{};
    await open(tester);
    expect(find.byType(UnverifiedInvite), findsOneWidget);
    expect(find.text(title), findsOneWidget);
    expect(find.text('重新登入'), findsOneWidget);
    expect(badge(tester), 2);
    await tap(tester, '晚點再說');
    expect(find.byType(UnverifiedInvite), findsNothing);
    await tap(tester, title);
    expect(find.byType(LedgerScreen), findsOneWidget);
    expect(find.byType(UnverifiedInvite), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, bell);
    expect(inSheet(title), findsOneWidget);
    expect(inSheet(trKey('uiLedgersJoinUnverified')), findsOneWidget);
  });

  group('有人加入我的帳本', () {
    testWidgets('一人一行，點了看那本帳的成員，看過就不再出現', (tester) async {
      server.joins = [
        joinRow(ledgerId: 'trip', ledger: '環島'),
        joinRow(name: '', email: 'shan@example.com'),
      ];
      server.others['/api/ledgers/trip/members'] = (_) => {
        'members': [
          {
            'id': 'u2',
            'email': 'mei@example.com',
            'displayName': '小美',
            'role': 'editor',
          },
        ],
      };
      server.others['/api/ledgers/trip/audit'] = (_) => <Object>[];
      server.others['/api/ledgers/trip/invitations'] = (_) => <Object>[];
      server.others['/api/auth/me'] = (_) => {
        'user': {'id': 'me'},
      };
      await tester.runAsync(api.ledgers);
      await open(tester);
      expect(find.text('shan@example.com 加入「我們家」了'), findsOneWidget);
      expect(badge(tester), 6, reason: '不是要處理的事');
      await tap(tester, '小美 加入「環島」了');
      expect(find.byType(LedgerScreen), findsOneWidget);
      expect(find.text('可以記帳和修改', findRichText: true), findsNothing);
      expect(find.text('小美'), findsOneWidget, reason: '直接看到成員，不用再點一次');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('小美 加入「環島」了'), findsNothing);
      expect(find.text('shan@example.com 加入「我們家」了'), findsOneWidget);
      await tap(tester, find.byTooltip('關閉'));
      expect(find.textContaining('加入「'), findsNothing);
    });

    testWidgets('在眼前停一下就算看過：這次留著，下次回到首頁才不見', (tester) async {
      server.joins = [joinRow()];
      await open(tester);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('小美 加入「我們家」了'), findsOneWidget);
      invites.dropSeenJoins(); // 主畫面換分頁時呼叫
      await tester.pumpAndSettle();
      expect(find.text('小美 加入「我們家」了'), findsNothing);
      await open(tester);
      expect(find.text('小美 加入「我們家」了'), findsNothing);
    });
  });

  testWidgets('下拉會重讀邀請', (tester) async {
    await open(tester, size: const Size(393, 800));
    expect(card, findsNothing);
    server.invites = [inviteRow()];
    await tester.fling(find.text('最近交易'), const Offset(0, 500), 1500);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(card, findsOneWidget);
  });

  testWidgets('隱藏金額時，邀請照樣看得懂', (tester) async {
    await setAmountsHidden(true);
    server.invites = [inviteRow()];
    await open(tester);
    expect(inCard('小華 邀請你一起記「我們家」'), findsOneWidget);
    expect(inCard('12 月 30 日 14:32 到期'), findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.byType(ApMoney)),
      findsNothing,
    );
  });

  testWidgets('報讀：標題、內容一段讀完，再依序是三顆按鈕；拒絕說得出是哪一本', (tester) async {
    final handle = tester.ensureSemantics();
    server.invites = [inviteRow()];
    await open(tester);
    final spoken = [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        (
          text: node.label.replaceAll('\n', ' '),
          button: node.flagsCollection.isButton,
          header: node.flagsCollection.isHeader,
          live: node.flagsCollection.isLiveRegion,
          tap: node.getSemanticsData().hasAction(SemanticsAction.tap),
        ),
    ];
    final at = spoken.indexWhere((node) => node.text.startsWith('小華 邀請你'));
    expect(spoken[at].header, isTrue);
    expect(spoken[at].live, isFalse, reason: '首頁的不搶著唸');
    expect(spoken[at].text, contains('hua@example.com'));
    expect(spoken[at].text, contains('到期'));
    expect(
      [for (final node in spoken.skip(at + 1).take(3)) node.text],
      ['加入帳本', '晚點再說', '拒絕「我們家」的邀請'],
    );
    expect(spoken.skip(at + 1).take(3).every((n) => n.button && n.tap), isTrue);
    for (final label in ['加入帳本', '晚點再說', '拒絕「我們家」的邀請']) {
      final size = tester.getSemantics(find.bySemanticsLabel(label)).rect.size;
      expect(size.height, greaterThanOrEqualTo(48), reason: label);
      expect(size.width, greaterThanOrEqualTo(48), reason: label);
    }
    handle.dispose();
  });

  testWidgets('連按兩下「晚點再說」，不會打開剛好移上來的交易', (tester) async {
    for (final (gap, still) in [(150, false), (400, false), (300, true)]) {
      server.invites = [inviteRow(id: 'twice-$gap')];
      invites.clear();
      await open(tester, size: const Size(390, 844), still: still);
      final later = find.text('晚點再說');
      await Scrollable.ensureVisible(tester.element(later), alignment: .5);
      await tester.pumpAndSettle();
      final at = tester.getCenter(later);
      await tester.tapAt(at);
      await tester.pump();
      await tester.pump(Duration(milliseconds: gap));
      strayTaps = 0;
      await tester.tapAt(at + const Offset(4, 3));
      await tester.pumpAndSettle();
      expect(strayTaps, 0);
      expect(card, findsNothing);
      expect(find.byType(DashboardScreen).hitTestable(), findsOneWidget);
      await quiet(tester);
    }
  });

  group('動態', () {
    testWidgets('出現時慢慢推開，收起時先淡掉；離開中的不能再按', (tester) async {
      await open(tester);
      server.invites = [inviteRow()];
      await invites.refresh(force: true);
      await tester.pump();
      final before = top(tester, find.text('本月結餘'));
      await tester.pump(const Duration(milliseconds: 40));
      final during = top(tester, find.text('本月結餘'));
      await tester.pumpAndSettle();
      final after = top(tester, find.text('本月結餘'));
      expect(before, lessThan(during));
      expect(during, lessThan(after));

      // 剛開始收的那一瞬間，按鈕還在原本的位置，最容易按到。
      final join = tester.getCenter(find.text('加入帳本'));
      invites.later(invites.expanded);
      await tester.pump();
      expect(tester.getCenter(find.text('加入帳本')), join);
      await tester.tapAt(join);
      await tester.pump(const Duration(milliseconds: 40));
      expect(card, findsOneWidget, reason: '還在淡掉');
      await tester.tap(find.text('加入帳本'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(card, findsNothing);
      expect(server.to(accept, 'POST'), isEmpty);
    });

    testWidgets('一打開就有的直接在位置上，不播', (tester) async {
      server.invites = [inviteRow()];
      await open(tester);
      final settled = top(tester, find.text('本月結餘'));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAssetPilotTheme(Brightness.light),
          home: const DashboardScreen(preferenceUserId: 'demo'),
        ),
      );
      await tester.pump();
      expect(tester.getSize(card).height, greaterThan(150));
      await tester.pumpAndSettle();
      expect(top(tester, find.text('本月結餘')), settled);
    });

    testWidgets('減少動態效果：下一格就到位', (tester) async {
      await open(tester, still: true);
      server.invites = [inviteRow()];
      await invites.refresh(force: true);
      await tester.pump();
      final shown = top(tester, find.text('本月結餘'));
      await tester.pumpAndSettle();
      expect(top(tester, find.text('本月結餘')), shown);
      expect(card, findsOneWidget);
      invites.later(invites.expanded);
      await tester.pump();
      expect(card, findsNothing);
    });
  });

  testWidgets('320 寬、字放到兩倍、名稱很長：不溢出，三顆按鈕都按得到', (tester) async {
    server.invites = [
      inviteRow(
        ledger: '二〇二六年中央山脈南二段縱走與後勤支援小隊公積金以及每個月固定的聚餐費用',
        inviter: '一位名字真的很長很長很長的朋友 Alexandria Montgomery-Fitzgerald',
        email: 'a.very.long.mailbox.name.that.never.ends@subdomain.example.com',
      ),
      inviteRow(id: 'inv2'),
    ];
    server.joins = [joinRow(ledger: '二〇二六年中央山脈南二段縱走與後勤支援小隊公積金')];
    for (final (size, text) in const [
      (Size(320, 6000), 1.0),
      (Size(320, 9000), 2.0),
      (Size(834, 3000), 1.0),
    ]) {
      invites.clear();
      await open(tester, size: size, text: text);
      expect(tester.takeException(), isNull, reason: '$size $text');
      for (final label in ['加入帳本', '晚點再說', '拒絕', '還有 1 個邀請']) {
        expect(
          find.text(label).hitTestable(),
          findsOneWidget,
          reason: '$size $text $label',
        );
      }
    }
  });
}
