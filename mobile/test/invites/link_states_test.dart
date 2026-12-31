// 從連結打開「帳本與成員」：每一種邀請狀態看到什麼、下一步去哪裡。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/ledger_invites.dart';
import 'package:assetpilot/platform/deep_link_service.dart';
import 'package:assetpilot/screens/ledger_screen.dart';
import 'package:assetpilot/screens/settings/confirm_identity.dart';
import 'package:assetpilot/screens/settings/invite_card.dart';
import 'package:assetpilot/screens/settings/invite_note.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/steps.dart';
import 'invite_answers.dart' show inviteRow, linkOf, mailToken, maskedLink;

void main() {
  late SettingsServer server;
  late int done;
  final invites = LedgerInvites.instance;

  setUp(() async {
    done = 0;
    server = SettingsServer();
    await server.install();
    await ApiClient.instance.setActiveLedgerId(personalLedger);
  });

  /// 和真的 App 一樣疊在別的頁面上，關掉就回到那裡。
  Future<void> open(
    WidgetTester tester, {
    String? token,
    bool invited = false,
    Size size = const Size(400, 6000),
  }) async {
    await openPage(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push<void>(
            ApPageRoute(
              builder: (_) => LedgerScreen(
                invitationToken: token,
                invited: invited,
                onInvitationClosed: () => done++,
              ),
            ),
          ),
          child: const Text('下面的頁面'),
        ),
      ),
      size: size,
    );
    await tester.tap(find.text('下面的頁面'));
    await settle(tester);
  }

  final card = find.byType(InviteCard), page = find.byType(LedgerScreen);
  String active() => ApiClient.instance.activeLedgerId;

  /// 接住複製的內容。
  List<String> clipboard(WidgetTester tester) {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add('${(call.arguments as Map)['text']}');
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    return copied;
  }

  testWidgets('B3 信箱對：看得到是誰、哪一本，加入後關掉這一頁', (tester) async {
    server
      ..invites = [inviteRow()]
      ..links[mailToken] = linkOf(inviteRow());
    await open(tester, token: mailToken);
    expect(has('小華 邀請你一起記「我們家」'), findsOneWidget, reason: '清單裡同一份不重複');
    expect(find.text('hua@example.com'), findsOneWidget);
    for (final text in ['加入帳本', '晚點再說', '拒絕']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(server.writes.map((r) => r.url.path), [
      '/api/ledgers/invitations/preview',
    ]);
    await press(tester, '加入帳本');
    expect(server.sent('POST /api/ledgers/invitations/accept').single, {
      'token': mailToken,
    });
    expect(active(), 'joined-inv1');
    expect(page, findsNothing);
    expect(find.text('下面的頁面'), findsOneWidget);
    expect((done, invites.welcome?.name), (1, '我們家'));
  });

  testWidgets('B3 晚點再說：收起這一張，記得這份放著了；下次打開還在', (tester) async {
    server
      ..invites = [
        inviteRow(),
        inviteRow(id: 'inv2', ledger: '登山社', inviter: '阿山'),
      ]
      ..links[mailToken] = linkOf(inviteRow());
    await open(tester, token: mailToken);
    expect(card, findsNWidgets(2));
    await press(tester, '晚點再說');
    expect(has('「我們家」'), findsNothing);
    expect(has('阿山 邀請你一起記「登山社」'), findsOneWidget);
    expect(find.text('晚點再說'), findsNothing);
    expect(find.text('邀請還留著，在「待處理」裡找得到'), findsOneWidget);
    expect((done, invites.expanded, invites.count), (1, null, 2));
    await open(tester);
    expect(card, findsNWidgets(2));
    expect(find.text('晚點再說'), findsNothing, reason: '自己打開的，離開就好');
  });

  testWidgets('B3 從這裡拒絕：用權杖回覆，說一聲', (tester) async {
    server.links[mailToken] = linkOf(inviteRow());
    await open(tester, token: mailToken);
    await press(tester, '拒絕');
    await press(tester, '拒絕邀請');
    expect(server.sent('POST /api/ledgers/invitations/decline').single, {
      'token': mailToken,
    });
    expect(find.text('已拒絕「我們家」的邀請'), findsOneWidget);
    expect((card.evaluate().length, done), (0, 1));
    expect(page, findsOneWidget);
  });

  testWidgets('B3a 還在讀：同一個位置是灰底，報讀說得出來；不先列出清單裡的', (tester) async {
    final handle = tester.ensureSemantics();
    server
      ..invites = [inviteRow()]
      ..links[mailToken] = linkOf(inviteRow());
    final slow = server.gates['/api/ledgers/invitations/preview'] =
        Completer<void>();
    await open(tester, token: mailToken);
    expect(find.byType(InviteReading), findsOneWidget);
    final reading = tester.getSemantics(find.byType(InviteReading));
    expect(reading.label, '正在讀取邀請…');
    expect(reading.flagsCollection.isLiveRegion, isTrue);
    expect(card, findsNothing);
    slow.complete();
    await settle(tester);
    expect(find.byType(InviteReading), findsNothing);
    expect(card, findsOneWidget);
    // 使用者就是為了它來的，讀到了馬上唸。
    final said = tester.getSemantics(has('小華 邀請你一起記'));
    expect(said.flagsCollection.isLiveRegion, isTrue);
    expect(said.flagsCollection.isHeader, isTrue);
    handle.dispose();
  });

  testWidgets('B4 登入的是別的帳號：寫出兩個信箱，可以換帳號或複製信箱', (tester) async {
    server.links[mailToken] = maskedLink();
    final copied = clipboard(tester);
    await open(tester, token: mailToken);
    expect(find.text('這封邀請是寄給別的信箱'), findsOneWidget);
    expect(
      find.text(
        '邀請寄給 hu•••@example.com，你現在用 demo@example.com 登入。'
        '換成那個信箱登入，邀請會自己出現。',
      ),
      findsOneWidget,
    );
    expect(has('請對方改邀請這個信箱'), findsOneWidget);
    expect(has('隱藏我的電子郵件'), findsNothing);
    await press(tester, '複製我的信箱');
    expect(copied, ['demo@example.com']);
    expect(find.text('複製好了，貼給對方就可以'), findsOneWidget);
    await press(tester, '換帳號登入');
    expect(find.text('要登出嗎？'), findsOneWidget);
    await press(tester, '取消');
    expect(done, 0, reason: '還沒處理完');
    await press(tester, '知道了');
    expect(find.text('這封邀請是寄給別的信箱'), findsNothing);
    expect(done, 1);
  });

  testWidgets('B4 用 Apple 隱藏信箱登入：說為什麼對不上', (tester) async {
    server.links[mailToken] = maskedLink();
    for (final relay in [
      'x7@privaterelay.appleid.com',
      'x7@private.icloud.com',
    ]) {
      server.user = {...server.user, 'email': relay};
      await open(tester, token: mailToken);
      expect(has('隱藏我的電子郵件'), findsOneWidget, reason: relay);
    }
  });

  testWidgets('B5 B6 B7 過期、收回、拒絕過、已經加入：各說各的原因', (tester) async {
    final row = inviteRow(left: const Duration(hours: -3));
    for (final (state, title, body) in [
      ('expired', '這個邀請過期了', '今天 17:00 到期的。想加入「我們家」，請 小華 再邀請一次。'),
      ('revoked', '這個邀請收回了', '想加入「我們家」的話，先問問 小華。'),
      (
        'declined',
        trKey('uiLedgersJoinRefusedTitle'),
        trKey('uiLedgersJoinRefused', {'ledger': '我們家', 'name': '小華'}),
      ),
      ('accepted', '你已經在這本帳裡', '不用再加入，直接打開就能用。'),
    ]) {
      done = 0;
      server.links[mailToken] = linkOf(
        row,
        state: state,
        ledgerId: state == 'accepted' ? 'home' : null,
      );
      await open(tester, token: mailToken);
      expect(find.text(title), findsOneWidget, reason: state);
      expect(find.text(body), findsOneWidget, reason: state);
      expect(find.text('加入帳本'), findsNothing, reason: state);
      if (state == 'accepted') {
        await press(tester, '打開這本帳');
        expect(active(), 'home');
        expect(invites.welcome, isNull, reason: '不是剛加入，不用再說明');
        expect(page, findsNothing);
      } else {
        expect(find.text('打開這本帳'), findsNothing);
        await press(tester, '知道了');
        expect(find.text(title), findsNothing);
        expect(page, findsOneWidget);
      }
      expect(done, 1, reason: state);
    }
  });

  testWidgets('B9 連結被切斷：不問伺服器；這個信箱有邀請時就在下面', (tester) async {
    server.invites = [inviteRow()];
    await open(tester, token: 'broken');
    expect(find.text('這個連結不完整'), findsOneWidget);
    expect(has('網址可能被切斷了'), findsOneWidget);
    expect(server.to('POST /api/ledgers/invitations/preview'), isEmpty);
    expect(card, findsOneWidget);
    expect(
      tester.getTopLeft(find.text('這個連結不完整')).dy,
      lessThan(tester.getTopLeft(card).dy),
    );
    await press(tester, '知道了');
    expect((find.text('這個連結不完整').evaluate().length, done), (0, 1));
    expect(card, findsOneWidget);
  });

  testWidgets('連結查不到（不是給我的、早就用過）：不說是哪一種', (tester) async {
    await open(tester, token: mailToken);
    expect(find.text('這個邀請不能用了'), findsOneWidget);
    expect(has('可能已經過期、被收回，或是用過了'), findsOneWidget);
    await press(tester, '知道了');
    expect(done, 1);
  });

  group('B10 從擁有者傳的網址來', () {
    testWidgets('有邀請就直接列出來，第一張可以晚點再說', (tester) async {
      server.invites = [inviteRow(), inviteRow(id: 'inv2', ledger: '登山社')];
      await open(tester, invited: true);
      expect(card, findsNWidgets(2));
      expect(find.text('晚點再說'), findsOneWidget);
      await press(tester, '晚點再說');
      expect((card.evaluate().length, done), (1, 1));
      expect(find.text('這個信箱沒有等待中的邀請'), findsNothing);
    });

    testWidgets('沒有邀請：說現在用哪個信箱，可以換帳號', (tester) async {
      server.ledgers = [ledgerRow(personalLedger, 'Personal')];
      await open(tester, invited: true);
      expect(find.text('這個信箱沒有等待中的邀請'), findsOneWidget);
      expect(has('你現在用 demo@example.com 登入'), findsOneWidget);
      expect(find.text('換帳號登入'), findsOneWidget);
      expect(find.text('複製我的信箱'), findsOneWidget);
      expect(find.text('打開這本帳'), findsNothing);
      await press(tester, '知道了');
      expect((find.text('這個信箱沒有等待中的邀請').evaluate().length, done), (0, 1));
    });

    testWidgets('已經加入過的人又點一次同一個連結：直接給他打開', (tester) async {
      await open(tester, invited: true); // 登山社是別人的帳本
      expect(
        find.text(trKey('uiLedgersJoinNoneIn', {'ledger': '登山社'})),
        findsOneWidget,
      );
      expect(find.text('複製我的信箱'), findsNothing);
      await press(tester, '打開這本帳');
      expect(active(), 'club');
      expect(ApiClient.instance.activeLedgerReadOnly, isTrue);
      expect(page, findsNothing);
    });

    testWidgets('App 開著時才寄來的：先重讀，不會說沒有邀請', (tester) async {
      await invites.refresh();
      expect((invites.loaded, invites.count), (true, 0));
      server.invites = [inviteRow()];
      final slow = server.gates['/api/ledgers/invitations'] = Completer<void>();
      await open(tester, invited: true);
      expect(find.text('這個信箱沒有等待中的邀請'), findsNothing);
      expect(find.byType(InviteReading), findsOneWidget);
      slow.complete();
      await settle(tester);
      expect(card, findsOneWidget);
    });
  });

  testWidgets('B14 連不上：可以再試一次，信裡的和擁有者傳的都一樣', (tester) async {
    for (final token in [mailToken, null]) {
      done = 0;
      invites.clear();
      server
        ..invites = [inviteRow()]
        ..links[mailToken] = linkOf(inviteRow())
        ..broken.addAll([
          '/api/ledgers/invitations',
          '/api/ledgers/invitations/preview',
        ]);
      await open(tester, token: token, invited: token == null);
      expect(find.text('現在讀不到這個邀請。'), findsOneWidget);
      expect(card, findsNothing);
      server.broken.clear();
      await press(tester, '再試一次');
      expect(find.text('現在讀不到這個邀請。'), findsNothing);
      expect(card, findsOneWidget);
      expect(done, 0);
    }
  });

  testWidgets('B15 伺服器還是舊版：照以前的說法，照樣可以加入，沒有拒絕', (tester) async {
    server
      ..oldInvites = true
      ..links[mailToken] = linkOf(inviteRow());
    await open(tester, token: mailToken);
    expect(find.text('有人邀請你一起記帳'), findsOneWidget);
    expect(has('加入後，你看得到那本帳的內容'), findsOneWidget);
    expect(find.text('拒絕'), findsNothing);
    expect(find.text('晚點再說'), findsNothing);
    await press(tester, '加入帳本');
    expect(active(), 'joined-inv1');
    expect((invites.welcome?.name, page.evaluate().length), ('我們家', 0));

    await open(tester, token: mailToken);
    await press(tester, '先不要');
    expect((card.evaluate().length, done), (0, 2));
  });

  testWidgets('B15 舊伺服器按了才知道不行：信箱不對、不能用、已經加入', (tester) async {
    server.oldInvites = true;
    for (final (status, title) in [
      (403, '這封邀請是寄給別的信箱'),
      (404, '這個邀請不能用了'),
      (409, '你已經在這本帳裡'),
    ]) {
      done = 0;
      server.refused['POST /api/ledgers/invitations/accept'] = (
        status,
        {'error': '不行'},
      );
      await open(tester, token: mailToken);
      await press(tester, '加入帳本');
      expect(find.text(title), findsOneWidget, reason: '$status');
      if (status == 403) expect(has('請用收到邀請的那個信箱登入'), findsOneWidget);
      await press(tester, '知道了');
      expect((find.text(title).evaluate().length, done), (0, 1));
      expect(active(), personalLedger);
    }
  });

  testWidgets('按了加入沒收到回應：留著，再按一次就進去', (tester) async {
    server
      ..invites = [inviteRow()]
      ..links[mailToken] = linkOf(inviteRow())
      ..lost.add('POST /api/ledgers/invitations/accept');
    await open(tester, token: mailToken);
    await press(tester, '加入帳本');
    expect(has('不確定有沒有加入'), findsOneWidget);
    expect((page.evaluate().length, done), (1, 0));
    await press(tester, '加入帳本');
    expect(active(), 'joined-inv1');
    expect(page, findsNothing);
  });

  group('還沒證明信箱', () {
    final title = trKey('uiLedgersJoinUnverifiedTitle');

    testWidgets('平常打開也看得到說明；從信裡的連結來就不用說，加入後就證明了', (tester) async {
      server.unverified = 1;
      await open(tester);
      expect(find.byType(UnverifiedInvite), findsOneWidget);
      expect(find.text(title), findsOneWidget);
      expect(find.text('晚點再說'), findsNothing);

      server.links[mailToken] = linkOf(inviteRow());
      await open(tester, token: mailToken);
      expect(card, findsOneWidget);
      expect(find.text(title), findsNothing);
      await press(tester, '加入帳本');
      expect((active(), invites.unverified), ('joined-inv1', 0));
    });

    testWidgets('重新登入以後就看得到；信箱還是不同時說一聲', (tester) async {
      final original = confirmMailbox;
      addTearDown(() => confirmMailbox = original);
      server.unverified = 1;
      bool? proved = false;
      confirmMailbox = (_) async => proved;
      await open(tester);
      await press(tester, '重新登入'); // 自己取消了
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text(title), findsOneWidget);

      proved = true;
      await press(tester, '重新登入');
      expect(find.text(trKey('uiAppLedgersOtherMailbox')), findsOneWidget);
      server
        ..unverified = 0
        ..invites = [inviteRow()];
      await press(tester, '重新登入');
      expect(card, findsOneWidget);
      expect(find.text(title), findsNothing);
    });

    testWidgets('沒有別的登入方式：登出再登入，之後接著打開邀請；取消就算了', (tester) async {
      final original = confirmMailbox, links = DeepLinkService.instance;
      addTearDown(() {
        confirmMailbox = original;
        links.takePending();
      });
      FlutterSecureStorage.setMockInitialValues({'authCookie': 'authToken=t'});
      await tester.runAsync(ApiClient.instance.init);
      server.unverified = 1;
      confirmMailbox = (_) async => null;
      await open(tester);
      await press(tester, '重新登入');
      expect(find.text('要登出嗎？'), findsOneWidget);
      await press(tester, '取消');
      expect(ApiClient.instance.isLoggedIn, isTrue);

      await press(tester, '重新登入');
      await tester.tap(find.text('登出').last);
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(ApiClient.instance.isLoggedIn, isFalse);
      expect('${links.pending.value}', 'assetpilot://ledger/invites');
    });

    testWidgets('從擁有者傳的網址來，也是說怎麼證明，不說沒有邀請', (tester) async {
      server.unverified = 1;
      await open(tester, invited: true);
      expect(find.text(title), findsOneWidget);
      expect(find.text('這個信箱沒有等待中的邀請'), findsNothing);
      await press(tester, '晚點再說');
      expect((find.text(title).evaluate().length, done), (0, 1));
    });
  });

  testWidgets('平板：邀請橫跨兩欄，讀到帳本前後是同一張，不會讀兩次', (tester) async {
    server
      ..invites = [inviteRow()]
      ..links[mailToken] = linkOf(inviteRow());
    await open(tester, token: mailToken, size: const Size(1100, 1800));
    expect(find.text('我的帳本'), findsOneWidget);
    expect(server.to('POST /api/ledgers/invitations/preview'), hasLength(1));
    final wide = tester.getRect(card);
    expect(wide.width, greaterThan(1000));
    expect(wide.bottom, lessThan(tester.getTopLeft(find.text('我的帳本')).dy));
  });

  testWidgets('報讀：連結的說明和按鈕都唸得出來，按得到', (tester) async {
    final handle = tester.ensureSemantics();
    for (final link in [
      linkOf(inviteRow()),
      maskedLink(),
      linkOf(inviteRow(), state: 'expired'),
    ]) {
      server.links[mailToken] = link;
      await open(tester, token: mailToken);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    }
    final nodes = tester.semantics.simulatedAccessibilityTraversal().toList();
    final note = nodes.firstWhere((n) => n.label.startsWith('這個邀請過期了'));
    expect(note.flagsCollection.isHeader, isTrue);
    expect(note.flagsCollection.isLiveRegion, isTrue);
    expect(
      nodes[nodes.indexOf(note) + 1].getSemanticsData().hasAction(
        SemanticsAction.tap,
      ),
      isTrue,
    );
    handle.dispose();
  });
}
