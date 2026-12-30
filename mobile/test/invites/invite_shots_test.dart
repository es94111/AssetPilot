// 帳本邀請的各種樣子。平常只檢查不溢出、不出錯；要存成圖：
//   AP_SHOTS=/tmp/shots flutter test test/invites/invite_shots_test.dart
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/ledger_invites.dart';
import 'package:assetpilot/platform/deep_link_service.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/ledger_screen.dart';
import 'package:assetpilot/screens/login_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../entry/entry_fixture.dart';
import '../home/fixture.dart' as home;
import '../settings/settings_fixture.dart';
import '../settings/settings_shots_test.dart'
    show draw, settle, tallIos, tapText;
import '../ui/shots.dart';
import 'invite_answers.dart' as answers;
import 'invite_answers.dart' show joinRow, linkOf, mailToken, maskedLink;

const _light = Brightness.light, _dark = Brightness.dark;
typedef _Look = (Device, Brightness, double);

const _iphone = (Device.iphone, _light, 1.0);
const _iphoneDark = (Device.iphone, _dark, 1.0);
const _android = (Device.android, _light, 1.0);
const _androidDark = (Device.android, _dark, 1.0);
const _pad = (Device.tablet, _light, 1.0);
const _padDark = (Device.tablet, _dark, 1.0);
const _padWide = (
  Device('pad-wide', TargetPlatform.iOS, Size(1112, 834), 24, 20),
  _light,
  1.0,
);

/// 支援的最窄的手機，字放到兩倍。
const _small = (
  Device('w320', TargetPlatform.android, Size(320, 2600), 32, 24),
  _light,
  2.0,
);
const _everywhere = [
  _iphone,
  _iphoneDark,
  _android,
  _androidDark,
  _pad,
  _padDark,
  _small,
];
const _phones = [_iphone, _androidDark];

const _longName = '二〇二六年中央山脈南二段縱走與後勤支援小隊公積金';

/// 每張圖都從沒按過「晚點再說」開始。
Future<void> forget(WidgetTester tester) async {
  LedgerInvites.instance.clear();
  await tester.runAsync(
    () async => (await SharedPreferences.getInstance()).clear(),
  );
}

void main() {
  group('首頁', () {
    late home.FakeHomeServer server;

    setUp(() async {
      // 帳本在台灣，現在是 2026/12/24 14:32。
      LedgerClock.reset();
      LedgerClock.overrideUtcNow = () => DateTime.utc(2026, 12, 24, 6, 32);
      addTearDown(() {
        LedgerClock.overrideUtcNow = null;
        LedgerClock.reset();
      });
      server = home.FakeHomeServer()..install();
      server.books = [
        ledgerRow(personalLedger, 'Personal'),
        ledgerRow('trip', '環島', members: 2),
      ];
      await ApiClient.instance.setActiveLedgerId(personalLedger);
    });

    Future<void> shots(
      WidgetTester tester,
      String name,
      Iterable<_Look> looks, {
      Future<void> Function()? act,
    }) async {
      await tester.runAsync(ApiClient.instance.ledgers);
      for (final (device, brightness, scale) in looks) {
        await forget(tester);
        await draw(
          tester,
          'home-$name',
          () =>
              DashboardScreen(preferenceUserId: 'demo', onLedgerChanged: () {}),
          [(device, brightness, scale)],
          act: act,
        );
      }
    }

    /// 看不到才捲，捲到中間，不會被首頁固定的頂欄蓋住。
    Future<void> tap(WidgetTester tester, String text) async {
      final target = find.text(text).last;
      if (target.hitTestable().evaluate().isEmpty) {
        await Scrollable.ensureVisible(tester.element(target), alignment: .5);
        await settle(tester);
      }
      await tester.tap(target);
      await settle(tester);
    }

    void emptyLedger() => server.home.addAll({
      'income': 0,
      'expense': 0,
      'net': 0,
      'budget': null,
      'previous': null,
      'daily': List.filled(24, 0),
      'previousDaily': <num>[],
      'categories': <Object>[],
      'incomeCategories': <Object>[],
      'recent': <Object>[],
      'upcoming': {'days': 7, 'expense': 0, 'income': 0, 'items': <Object>[]},
      'netWorth': {'total': 0, 'cash': 0, 'stocks': 0, 'debt': 0},
      'todo': <String, Object?>{},
    });

    testWidgets('邀請卡片', (tester) async {
      server.invites = [answers.inviteRow()];
      await shots(tester, 'invite', _everywhere);
      server.invites = [
        answers.inviteRow(role: 'viewer', left: const Duration(hours: 9)),
        answers.inviteRow(id: 'inv2', ledger: '登山社'),
        answers.inviteRow(id: 'inv3', ledger: '旅行'),
      ];
      await shots(tester, 'invite-more', _phones);
      server.invites = [
        answers.inviteRow(
          ledger: _longName,
          inviter: '一位名字很長的朋友 Alexandria Montgomery-Fitzgerald',
          email: 'a.very.long.mailbox.name.that.never.ends@sub.example.com',
        ),
      ];
      await shots(tester, 'invite-long', [_android, _small]);
      server
        ..invites = []
        ..unverified = 1;
      await shots(tester, 'invite-unverified', _phones);
    });

    testWidgets('新帳號、收起以後、按了沒有回應', (tester) async {
      server.invites = [answers.inviteRow()];
      await shots(tester, 'invite-later', [
        _iphone,
        _androidDark,
        _small,
      ], act: () => tap(tester, '晚點再說'));
      server.others['/api/ledgers/invitations/accept'] = (_) =>
          throw Exception('lost');
      await shots(
        tester,
        'invite-unsure',
        _phones,
        act: () => tap(tester, '加入帳本'),
      );
      await shots(tester, 'invite-decline', [
        ..._phones,
        _small,
      ], act: () => tap(tester, '拒絕'));
      emptyLedger();
      await shots(tester, 'invite-new', [_iphone, _android, _pad]);
    });

    testWidgets('鈴鐺與切換帳本', (tester) async {
      server.invites = [answers.inviteRow()];
      await shots(
        tester,
        'invite-bell',
        _phones,
        act: () async {
          await tester.tap(
            find.byWidgetPredicate(
              (w) => w is ApIconButton && w.icon == ApIcons.bell,
            ),
          );
          await settle(tester);
        },
      );
      await shots(
        tester,
        'invite-switcher',
        _phones,
        act: () => tap(tester, '個人帳本'),
      );
    });

    testWidgets('剛加入，以及有人加入', (tester) async {
      Future<void> joined(
        String role,
        String name,
        Iterable<_Look> looks,
      ) async {
        for (final look in looks) {
          await forget(tester);
          await tester.runAsync(() async {
            server.books = [
              ledgerRow(personalLedger, 'Personal'),
              ledgerRow('home', '我們家', role: role, members: 3),
            ];
            await ApiClient.instance.ledgers();
            await LedgerInvites.instance.enter((
              id: 'home',
              name: '我們家',
              readOnly: role == 'viewer',
            ));
          });
          await draw(
            tester,
            'home-$name',
            () => DashboardScreen(
              preferenceUserId: 'demo',
              onLedgerChanged: () {},
            ),
            [look],
          );
        }
      }

      await joined('editor', 'joined-editor', _everywhere);
      await joined('viewer', 'joined-viewer', _phones);
      emptyLedger();
      await joined('editor', 'joined-empty', [_iphone, _android]);
      await ApiClient.instance.setActiveLedgerId(personalLedger);
      server
        ..home = home.demo('home')
        ..joins = [
          joinRow(),
          joinRow(ledgerId: 'trip', ledger: _longName, name: '阿山'),
        ];
      await shots(tester, 'member-joined', [_iphone, _androidDark, _small]);
    });
  });

  group('帳本與成員', () {
    late SettingsServer server;

    setUp(() async {
      server = SettingsServer();
      await server.install();
      await ApiClient.instance.setActiveLedgerId(personalLedger);
    });

    Future<void> page(
      WidgetTester tester,
      String name,
      Iterable<_Look> looks, {
      String? token,
      bool invited = false,
      Future<void> Function()? act,
    }) async {
      for (final look in looks) {
        await forget(tester);
        await draw(
          tester,
          'ledgers-$name',
          () => LedgerScreen(invitationToken: token, invited: invited),
          [look],
          act: act,
        );
      }
    }

    testWidgets('從連結打開的每一種狀態', (tester) async {
      final row = answers.inviteRow();
      server.links[mailToken] = linkOf(row);
      await page(tester, 'link', [..._everywhere, _padWide], token: mailToken);
      server.links[mailToken] = maskedLink();
      await page(tester, 'link-wrong', [
        ..._phones,
        _pad,
        _small,
      ], token: mailToken);
      for (final state in ['expired', 'revoked', 'declined', 'accepted']) {
        server.links[mailToken] = linkOf(
          answers.inviteRow(left: const Duration(hours: -30)),
          state: state,
          ledgerId: state == 'accepted' ? 'home' : null,
        );
        await page(tester, 'link-$state', [_iphone], token: mailToken);
      }
      server.links.clear();
      await page(tester, 'link-gone', [_androidDark], token: mailToken);
      await page(tester, 'link-broken', [_iphone], token: 'broken');
      await page(tester, 'none-joined', [_iphone], invited: true);
      server.ledgers = server.ledgers.take(1).toList();
      server.user = {...server.user, 'email': 'x7@privaterelay.appleid.com'};
      await page(tester, 'none', [..._phones, _small], invited: true);
      server.broken.add('/api/ledgers/invitations/preview');
      await page(tester, 'link-unread', [_iphone], token: mailToken);
      server
        ..broken.clear()
        ..oldInvites = true;
      await page(tester, 'link-old', [_androidDark], token: mailToken);
    });

    testWidgets('平常打開：全部列出來；還沒證明信箱', (tester) async {
      server.invites = [
        answers.inviteRow(),
        answers.inviteRow(
          id: 'inv2',
          ledger: '登山社',
          inviter: '阿山',
          email: 'shan@example.com',
          role: 'viewer',
        ),
      ];
      await page(tester, 'invites', [
        (tallIos, _light, 1.0),
        _androidDark,
        _pad,
      ]);
      server
        ..invites = []
        ..unverified = 1;
      await page(tester, 'unverified', _phones);
    });

    testWidgets('擁有者：等對方加入、跟對方說一聲', (tester) async {
      server.invitations = [
        sentRow('i1', 'hua@example.com'),
        sentRow(
          'i2',
          'uncle@example.com',
          role: 'viewer',
          left: const Duration(days: -2),
        ),
        sentRow('i3', 'shan@example.com', role: 'viewer', declined: true),
      ];
      // 平板左邊是清單，點了右邊才換成那一本。
      Future<void> own() => tapText(tester, '我們家');
      Future<void> waiting() async {
        await own();
        await tester.scrollUntilVisible(
          find.text('等對方加入'),
          200,
          scrollable: find.byType(Scrollable).hitTestable().last,
        );
        await tester.ensureVisible(find.text('等對方加入'));
        await settle(tester);
      }

      await page(tester, 'sent-list', [
        (tallIos, _light, 1.0),
        (tallIos, _dark, 1.0),
        _android,
        _pad,
        _padWide,
        _small,
      ], act: waiting);
      await page(
        tester,
        'sheet-remind',
        [..._phones, _pad, _small],
        act: () async {
          await waiting();
          await tapText(tester, '再提醒');
        },
      );
      Future<void> invite() async {
        await own();
        await tapText(tester, '邀請成員');
        await tester.enterText(find.byType(TextField).last, 'mei2@example.com');
        await tapText(tester, '寄出邀請');
      }

      await page(tester, 'sheet-sent', [
        ..._phones,
        _android,
        _pad,
      ], act: invite);
      server.mails = false;
      await page(
        tester,
        'sheet-sent-no-mail',
        [_iphone, _androidDark],
        act: () async {
          await invite();
          await tapText(tester, '複製文字');
        },
      );
      server.mails = true;
      for (final look in _phones) {
        server.refused['POST /api/ledgers/home/members'] = (
          429,
          {'error': '明天再試', 'code': 'invitation_too_soon'},
        );
        await page(
          tester,
          'sheet-too-soon',
          [look],
          act: () async {
            await waiting();
            await tapText(tester, '再提醒');
            await tapText(tester, '再寄一次信');
          },
        );
      }
    });
  });

  testWidgets('登入頁', (tester) async {
    addTearDown(DeepLinkService.instance.takePending);
    Future<void> login(
      String name,
      Iterable<_Look> looks, {
      Map<String, dynamic>? preview,
      Future<void> Function(LoginServer server)? act,
    }) async {
      for (final (index, (device, brightness, scale)) in looks.indexed) {
        final server = LoginServer()..install(tester);
        server.others['/api/ledgers/invitations/preview'] = (_) =>
            preview == null ? reply({}, 404) : reply(preview);
        await tester.runAsync(DeepLinkService.instance.start);
        await shoot(
          tester,
          'login-$name',
          device,
          LoginScreen(key: UniqueKey(), onLoggedIn: () {}),
          brightness: brightness,
          textScale: scale,
          act: () async {
            await tester.pump(const Duration(seconds: 2));
            // 每次用不同的權杖，同一個連結在兩秒內只算一次。
            final token = '${name.hashCode.toRadixString(16)}$index'
                .replaceAll('-', '')
                .padLeft(64, 'a');
            await server.comeBack(
              tester,
              Uri.parse(
                'https://asset.shao.one/settings/ledgers?invite=$token',
              ),
            );
            await act?.call(server);
          },
        );
      }
    }

    const looks = [_iphone, _iphoneDark, _android, _pad, _small];
    await login('invite', looks, preview: maskedLink(canRegister: true));
    await login('invite-any', _phones);
    await login(
      'invite-not-allowed',
      [_iphone, _androidDark],
      preview: maskedLink(),
      act: (server) async {
        server.login = reply({'error': '此 Email 未被管理員允許註冊'}, 403);
        await server.press(tester, find.text('使用 Google 登入'));
        await server.comeBack(tester, googleBack);
      },
    );
  });
}
