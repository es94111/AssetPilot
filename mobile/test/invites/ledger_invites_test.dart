// 共用的那一份邀請清單：什麼時候重讀、換人登入、收起來與再展開，只記在這台手機。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/ledger_invites.dart';
import 'package:assetpilot/screens/settings/settings_act.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../home/fixture.dart';
import 'invite_answers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final invites = LedgerInvites.instance, api = ApiClient.instance;
  late FakeHomeServer server;
  late DateTime now;

  int asked() => server.to('/api/ledgers/invitations').length;
  List<String> ids(Iterable<LedgerInvite> list) => [
    for (final invite in list) invite.id,
  ];
  void wait(Duration time) => now = now.add(time);

  setUp(() {
    now = DateTime.utc(2026, 12, 24, 12);
    LedgerClock.overrideUtcNow = () => now;
    addTearDown(() => LedgerClock.overrideUtcNow = null);
    server = FakeHomeServer()..install();
  });

  /// 重開 App：手機裡的紀錄還在，讀到的都沒有了。
  Future<void> reopen() async {
    invites.clear();
    await invites.refresh();
  }

  test('一分鐘內不重讀，自己要求的才讀；同時要的只送一次', () async {
    await Future.wait([invites.refresh(), invites.refresh(force: true)]);
    expect(asked(), 1);
    wait(const Duration(seconds: 59));
    await invites.refresh();
    expect(asked(), 1);
    await invites.refresh(force: true);
    expect(asked(), 2);
    wait(const Duration(seconds: 61));
    await invites.refresh();
    expect(asked(), 3);
  });

  test('讀不到時留著原本的；從來沒讀到就是沒有，不當成零份', () async {
    server.broken.add('/api/ledgers/invitations');
    // 伺服器出錯不會自己重試，斷線才會。
    await invites.refresh();
    expect((invites.loaded, invites.failed, invites.count), (false, true, 0));

    server
      ..broken.clear()
      ..invites = [inviteRow()];
    await invites.refresh(force: true);
    expect(ids(invites.open), ['inv1']);
    server.broken.add('/api/ledgers/invitations');
    await invites.refresh(force: true);
    expect(ids(invites.open), ['inv1']);
    expect(invites.failed, isFalse);
  });

  test('舊的伺服器沒有這個功能：安靜地什麼都沒有', () async {
    server
      ..oldInvites = true
      ..invites = [inviteRow()];
    await invites.refresh();
    expect((invites.count, invites.expanded), (0, null));
  });

  test('登出就清掉，換人登入看不到上一個人的，慢回來的也不算', () async {
    FlutterSecureStorage.setMockInitialValues({'authCookie': 'authToken=hua'});
    await api.init();
    server.invites = [inviteRow()];
    server.joins = [joinRow()];
    await invites.refresh();
    expect(invites.count, 1);

    final slow = Completer<void>();
    ApiClient.testClientFactory = () => MockClient((request) async {
      final answer = await server.handle(request);
      if (request.url.path == '/api/ledgers/invitations') await slow.future;
      return answer;
    });
    final behind = invites.refresh(force: true);
    await api.logout();
    expect(
      (invites.loaded, invites.count, invites.joins.length),
      (false, 0, 0),
    );

    // 下一個人登入以後，上一個人的回應才到。
    FlutterSecureStorage.setMockInitialValues({'authCookie': 'authToken=mei'});
    await api.init();
    slow.complete();
    await behind;
    expect((invites.loaded, invites.count), (false, 0));
    server
      ..invites = [inviteRow(id: 'mei', ledger: '登山社')]
      ..joins = [];
    await invites.refresh();
    expect(ids(invites.open), ['mei']);
    await api.logout();
  });

  test('加入還在路上就登出，之後才斷線：不留給下一個人', () async {
    Future<void> signIn(String who) async {
      FlutterSecureStorage.setMockInitialValues({
        'authCookie': 'authToken=$who',
      });
      await api.init();
    }

    await signIn('hua');
    server.invites = [inviteRow()];
    await invites.refresh();
    final slow = Completer<void>(), act = Act(), mine = invites.expanded!;
    ApiClient.testClientFactory = () => MockClient((request) async {
      if (!request.url.path.endsWith('/accept')) return server.handle(request);
      await slow.future;
      throw Exception('斷線');
    });
    final joining = act.run(
      () => invites.accept(mine),
      onUnsure: () => invites.hold(mine),
    );
    await pumpEventQueue();
    await api.logout();
    await signIn('mei');
    slow.complete();
    expect(await joining, isFalse);
    server.invites = [inviteRow(id: 'mei', ledger: '登山社')];
    await invites.refresh();
    expect(ids(invites.open), ['mei']);
    await api.logout();
  });

  group('晚點再說', () {
    test('一次收起全部，重開 App 也還收著；又來一份只展開新的', () async {
      server.invites = [inviteRow(), inviteRow(id: 'inv2', ledger: '登山社')];
      await invites.refresh();
      expect(invites.expanded!.id, 'inv1');
      expect(invites.showing, isTrue);
      invites.later(invites.expanded);
      expect(
        (invites.expanded, invites.showing, invites.count),
        (null, false, 2),
      );
      await reopen();
      expect((invites.expanded, invites.count), (null, 2));

      server.invites = [inviteRow(id: 'inv3', ledger: '旅行'), ...server.invites];
      await invites.refresh(force: true);
      expect(invites.expanded!.id, 'inv3');
    });

    test('剩不到一天時各自再展開一次，那時再按才收到底', () async {
      server.invites = [
        inviteRow(left: const Duration(days: 3)),
        inviteRow(id: 'inv2', left: const Duration(days: 3)),
      ];
      await invites.refresh();
      invites.later(invites.expanded);
      wait(const Duration(days: 2, hours: 1));
      expect(invites.expanded!.id, 'inv1');
      expect(invites.endsSoon(invites.expanded!), isTrue);
      invites.later(invites.expanded);
      expect(invites.expanded!.id, 'inv2', reason: '另一份也要說快到期了');
      invites.later(invites.expanded);
      expect((invites.expanded, invites.count), (null, 2));
      await reopen();
      expect(invites.expanded, isNull);
      wait(const Duration(hours: 23));
      expect(invites.count, 0, reason: '到期就不見');
    });

    test('一收到就剩不到一天：只展開一次', () async {
      server.invites = [inviteRow(left: const Duration(hours: 5))];
      await invites.refresh();
      invites.later(invites.expanded);
      wait(const Duration(hours: 4));
      expect(invites.expanded, isNull);
    });

    test('還沒證明信箱的只知道份數：多一份再提醒一次，換人登入不受影響', () async {
      server.unverified = 1;
      await invites.refresh();
      expect((invites.expandsUnverified, invites.count), (true, 1));
      invites.later();
      expect((invites.expandsUnverified, invites.showing), (false, false));
      server.unverified = 2;
      await invites.refresh(force: true);
      expect(invites.expandsUnverified, isTrue);
      invites.later();

      // 份數分不出是誰的，登出要忘掉。
      invites.clear();
      await Future<void>.delayed(Duration.zero);
      await invites.refresh();
      expect(invites.expandsUnverified, isTrue);
    });
  });

  test('有人看著時，剩不到一天和到期都會自己通知', () async {
    now = DateTime.now().toUtc();
    LedgerClock.overrideUtcNow = null;
    server.invites = [
      inviteRow(left: const Duration(days: 1, milliseconds: 150)),
      inviteRow(id: 'inv2', left: const Duration(milliseconds: 300)),
    ];
    await invites.refresh();
    invites.later(invites.open.first);
    expect(ids(invites.open), ['inv1', 'inv2']);
    var told = 0;
    void count() => told++;
    invites.addListener(count);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(told, greaterThanOrEqualTo(2));
    expect(ids(invites.open), ['inv1']);
    expect(invites.expanded!.id, 'inv1', reason: '進到最後一天，再展開一次');
    invites.removeListener(count);
  });

  group('回覆', () {
    test('加入用識別碼，信裡的連結用權杖；已經加入再按一次也算成功', () async {
      server.invites = [inviteRow()];
      server.links[mailToken] = linkOf(inviteRow(id: 'inv2', role: 'viewer'));
      await invites.refresh();
      expect(await invites.accept(invites.expanded!), (
        id: 'joined-inv1',
        name: '我們家',
        readOnly: false,
      ));
      expect(invites.count, 0);
      final byMail = LedgerInvite.fromJson(
        server.links[mailToken]!,
        token: mailToken,
      );
      for (var i = 0; i < 2; i++) {
        final joined = await invites.accept(byMail);
        expect((joined.id, joined.readOnly), ('joined-inv2', true));
      }
      expect(
        [
          for (final r in server.to('/api/ledgers/invitations/accept', 'POST'))
            r.body,
        ],
        [
          '{"invitationId":"inv1"}',
          '{"token":"$mailToken"}',
          '{"token":"$mailToken"}',
        ],
      );
    });

    test('比較舊的伺服器不說名稱，自己去問；問不到寫「共用帳本」', () async {
      server
        ..oldInvites = true
        ..links[mailToken] = linkOf(inviteRow());
      final invite = LedgerInvite.unread(mailToken);
      expect((await invites.accept(invite)).name, '我們家');
      server.broken.add('/api/ledgers');
      expect((await invites.accept(invite)).name, '共用帳本');
    });

    test('沒收到回應的留著：重讀後清單裡沒有了，還是可以再按一次', () async {
      server.invites = [inviteRow()];
      await invites.refresh();
      final invite = invites.expanded!;
      invites.hold(invite);
      server.invites = [];
      await invites.refresh(force: true);
      expect(invites.expanded!.id, 'inv1');
      invites.drop(invite);
      expect(invites.count, 0);
    });

    test('拒絕：馬上不見，早就收回的也算完成，其他錯誤留著', () async {
      server.invites = [inviteRow()];
      await invites.refresh();
      final invite = invites.expanded!;
      server.rejected['/api/ledgers/invitations/decline'] = 500;
      await expectLater(invites.decline(invite), throwsA(isA<ApiException>()));
      expect(invites.count, 1);
      server.rejected['/api/ledgers/invitations/decline'] = 404;
      await invites.decline(invite);
      expect(invites.count, 0);
    });

    test('回覆以前送出的讀取，回來時不會把那一份帶回來', () async {
      server.invites = [inviteRow()];
      await invites.refresh();
      final slow = Completer<void>();
      var first = true;
      ApiClient.testClientFactory = () => MockClient((request) async {
        final answer = await server.handle(request);
        if (request.method == 'GET' && first) {
          first = false;
          await slow.future;
        }
        return answer;
      });
      final before = invites.refresh(force: true);
      await invites.decline(invites.expanded!);
      slow.complete();
      await before;
      expect(invites.count, 0);
    });
  });

  test('有人加入：看過先留著，離開首頁才不見；看過成員就只收那一本', () async {
    server.joins = [
      joinRow(),
      joinRow(
        ledgerId: 'club',
        ledger: '登山社',
        name: '',
        email: 'shan@example.com',
      ),
    ];
    await invites.refresh();
    expect([for (final j in invites.joins) j.who], ['小美', 'shan@example.com']);
    invites.sawJoins();
    expect(invites.joins, hasLength(2));
    invites.dropSeenJoins();
    expect(invites.joins, isEmpty);
    await reopen();
    expect(invites.joins, isEmpty);

    server.joins = [joinRow(ago: const Duration(minutes: 1)), ...server.joins];
    await invites.refresh(force: true);
    expect(invites.joins, hasLength(1));
    invites.closeJoins('club');
    expect(invites.joins, hasLength(1));
    invites.closeJoins('home');
    expect(invites.joins, isEmpty);
  });

  test('名稱裡的換行和改變文字方向的字元拿掉，表情符號留著', () {
    final invite = LedgerInvite.fromJson(
      inviteRow(ledger: ' 家\n\nAssetPilot\u202E 官方 ', inviter: '👨‍👩‍👧 一家'),
    );
    expect(invite.ledgerName, '家 AssetPilot 官方');
    expect(invite.inviterName, '👨‍👩‍👧 一家');
  });

  test('手機裡的紀錄看不懂時，當成什麼都沒記', () async {
    server.invites = [inviteRow()];
    await invites.refresh();
    invites.later(invites.expanded);
    await Future<void>.delayed(Duration.zero);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('ledgerInvites.marks', '[1,2');
    await reopen();
    expect(invites.expanded!.id, 'inv1');
  });
}
