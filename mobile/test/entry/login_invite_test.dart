// 還沒登入就點了邀請：登入頁說要用哪個信箱、能不能自己建立帳號，不寫誰邀請、哪一本。
import 'package:assetpilot/platform/deep_link_service.dart';
import 'package:assetpilot/screens/login_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../invites/invite_answers.dart' show inviteRow, linkOf, maskedLink;
import '../ui/tx_fixture.dart' show Json, reply;
import 'entry_fixture.dart';

const _preview = '/api/ledgers/invitations/preview';

/// 信裡的連結。同一個連結在兩秒內只算一次，所以每個測試用不同的權杖。
Uri _mail(String letter) =>
    Uri.parse('https://asset.shao.one/settings/ledgers?invite=${letter * 64}');
final _shared = Uri.parse(
  'https://asset.shao.one/settings/ledgers?invited=1&openExternalBrowser=1',
);
const _first = '第一次來，登入就會建立帳號。';

void main() {
  tearDown(DeepLinkService.instance.takePending);

  /// 打開登入頁。[link] 是在它打開以後才送來的連結。
  Future<LoginServer> open(
    WidgetTester tester, {
    Json? config,
    Json? preview,
    Uri? link,
    Size size = const Size(390, 844),
    double text = 1,
  }) async {
    final server = LoginServer(config: config)..install(tester);
    server.others[_preview] = (_) =>
        preview == null ? reply({'error': '邀請連結無效或已失效'}, 404) : reply(preview);
    await tester.runAsync(DeepLinkService.instance.start);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: buildAssetPilotTheme(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: LoginScreen(onLoggedIn: () {}),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    if (link != null) {
      expect(find.text('登入後繼續記帳'), findsOneWidget);
      await server.comeBack(tester, link);
    }
    await server.settle(tester);
    return server;
  }

  Finder has(String text) => find.textContaining(text);

  testWidgets('B1 信裡的連結：說用哪個信箱，不寫誰邀請、哪一本', (tester) async {
    // 就算伺服器多說了，也不能出現在還沒登入的頁面上。
    final server = await open(
      tester,
      link: _mail('a'),
      preview: {...linkOf(inviteRow()), ...maskedLink()},
    );
    expect(find.text('登入後繼續記帳'), findsNothing);
    expect(find.text('登入後就能打開共用帳本的邀請'), findsOneWidget);
    expect(find.text('請用 hu•••@example.com 登入，才能加入。'), findsOneWidget);
    expect(has('小華'), findsNothing);
    expect(has('我們家'), findsNothing);
    expect(has(_first), findsNothing, reason: '要先由管理員加入名單');
    final asked = server.requests.where((r) => r.url.path == _preview);
    expect(asked.single.url.query, isEmpty, reason: '權杖不能進網址紀錄');
    expect(asked.single.body, contains('a' * 64));
  });

  testWidgets('B1 這個信箱能註冊：說第一次來會建立帳號，「登不進去」裡也一樣', (tester) async {
    await open(
      tester,
      link: _mail('b'),
      preview: maskedLink(canRegister: true),
    );
    expect(has(_first), findsOneWidget);
    expect(has('不要選「隱藏我的電子郵件」'), findsOneWidget);
    await tester.tap(find.text('登不進去？'));
    await tester.pump();
    expect(has('就會幫你建立帳號'), findsOneWidget);
    expect(has('請管理員先加入你的信箱'), findsNothing);
  });

  testWidgets('B2 擁有者傳的網址、讀不到的連結：請他用收到邀請的信箱', (tester) async {
    final gone = _mail('c');
    for (final link in [
      _shared,
      gone,
      Uri.parse('https://asset.shao.one/settings/ledgers?invite=cut'),
    ]) {
      DeepLinkService.instance.takePending();
      final server = await open(tester, link: link);
      expect(find.text('登入後就能打開共用帳本的邀請'), findsOneWidget, reason: '$link');
      expect(find.text('請用收到邀請的那個信箱登入。'), findsOneWidget, reason: '$link');
      expect(has(_first), findsNothing, reason: '$link');
      expect(
        server.requests.where((r) => r.url.path == _preview).length,
        link == gone ? 1 : 0,
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('開放註冊但有名單：只收名單上的人，不能說登入就會建立帳號', (tester) async {
    for (final (allowlist, opens) in [(true, false), (false, true)]) {
      DeepLinkService.instance.takePending();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2100)),
      );
      await open(
        tester,
        link: _shared,
        config: {...loginConfig(open: true), 'allowlistEnabled': allowlist},
      );
      expect(has(_first), opens ? findsOneWidget : findsNothing);
      await tester.ensureVisible(find.text('登不進去？'));
      await tester.tap(find.text('登不進去？'));
      await tester.pump();
      expect(has('請管理員先加入你的信箱'), opens ? findsNothing : findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('B13 信箱不在名單上：邀請還留著，說要請誰幫忙；沒有邀請時照舊', (tester) async {
    final server = await open(tester, link: _mail('d'), preview: maskedLink());
    server.login = reply({'error': '此 Email 未被管理員允許註冊'}, 403);
    await server.press(tester, find.text('使用 Google 登入'));
    await server.comeBack(tester, googleBack);
    expect(find.text('這個信箱還不能註冊'), findsOneWidget);
    expect(has('邀請還留著。把這個畫面傳給邀請你的人'), findsOneWidget);
    expect(find.text('登入後就能打開共用帳本的邀請'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    DeepLinkService.instance.takePending();
    final plain = await open(tester);
    plain.login = reply({'error': '此 Email 未被管理員允許註冊'}, 403);
    await plain.press(tester, find.text('使用 Google 登入'));
    await plain.comeBack(tester, googleBack);
    expect(has('邀請還留著'), findsNothing);
    expect(has('請使用管理員已允許的信箱'), findsOneWidget);
  });

  testWidgets('其他連結（桌面小工具）等著時，照平常的說法', (tester) async {
    await open(
      tester,
      link: Uri.parse('assetpilot://transaction/new?type=expense&amount=120'),
    );
    expect(find.text('登入後繼續記帳'), findsOneWidget);
    expect(has('邀請'), findsNothing);
  });

  testWidgets('320 寬、兩倍字級不溢出；報讀接在標題後面', (tester) async {
    final handle = tester.ensureSemantics();
    final preview = maskedLink(
      hint: 'ab•••@a-really-long-company-name.example.com.tw',
      canRegister: true,
    );
    await open(
      tester,
      link: _mail('e'),
      preview: preview,
      size: const Size(320, 640),
      text: 2,
    );
    expect(tester.takeException(), isNull);
    // 重新打開時邀請還在等，不用再送一次連結。
    await open(tester, preview: preview, size: const Size(320, 2400), text: 2);
    final spoken = [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        node.label,
    ];
    int at(String text) => spoken.indexWhere((s) => s.contains(text));
    final order = [
      at('AssetPilot'),
      at('共用帳本的邀請'),
      at('ab•••@'),
      at('使用 Passkey 登入'),
      at(_first),
      at('登不進去？'),
    ];
    expect(order, everyElement(greaterThanOrEqualTo(0)));
    expect(order, [...order]..sort());
    handle.dispose();
  });
}
