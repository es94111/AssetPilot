// 登入頁：該出現的按鈕、失敗的原因、等待時的說明。登入流程本身照舊，這裡走完整條路。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/entry/login_problem.dart';
import 'package:assetpilot/screens/login_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../ui/tx_fixture.dart' show reply;
import 'entry_fixture.dart';

void main() {
  final google = find.text('使用 Google 登入');
  final passkey = find.text('使用 Passkey 登入');

  Future<LoginServer> open(WidgetTester tester, [LoginServer? server]) async {
    server ??= LoginServer();
    server.install(tester);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: LoginScreen(onLoggedIn: () {}),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    return server;
  }

  void says(LoginTrouble trouble) {
    expect(find.text(trouble.title), findsOneWidget);
    expect(find.text(trouble.hint), findsOneWidget);
  }

  testWidgets('伺服器沒開 Google 時不出現那顆按鈕，並說明原因', (tester) async {
    await open(tester, LoginServer(config: loginConfig(google: false)));
    expect(passkey, findsOneWidget);
    expect(google, findsNothing);
    expect(find.text('目前可使用 Passkey 登入。'), findsOneWidget);
  });

  testWidgets('連不上伺服器時說得出來，可以再載入一次', (tester) async {
    final server = LoginServer()..config = null;
    await open(tester, server);
    expect(google, findsNothing);
    expect(find.text('登入方式沒有全部載入'), findsOneWidget);
    server.config = loginConfig();
    await tester.tap(find.text('再試一次'));
    await tester.pump();
    await tester.pump();
    expect(google, findsOneWidget);
    expect(find.text('登入方式沒有全部載入'), findsNothing);
  });

  testWidgets('Google：等待時說明，帳號停用時講原因', (tester) async {
    final server = await open(tester);
    await server.press(tester, google);
    expect(server.opened.single.host, 'accounts.google.com');
    expect(find.textContaining('完成後會回到這裡'), findsOneWidget);
    await server.comeBack(tester, googleBack);
    expect(server.bodyOf('/api/auth/google')['code'], 'code-1');
    says(LoginTrouble.disabled);
    expect(find.textContaining('完成後會回到這裡'), findsNothing);
  });

  testWidgets('Google：忽略其他來源與重複欄位後仍接受本次回呼', (tester) async {
    final server = await open(tester);
    await server.press(tester, google);
    for (final link in [
      'https://other.invalid/app/google-callback?code=ignored&state=${LoginServer.state}',
      'assetpilot://google-callback/wrong?code=ignored&state=${LoginServer.state}',
      'assetpilot://google-callback?code=a&code=b&state=${LoginServer.state}',
      'assetpilot://google-callback?code=a&error=b&state=${LoginServer.state}',
    ]) {
      await server.comeBack(tester, Uri.parse(link));
      expect(server.requests.where((r) => r.method == 'POST'), isEmpty);
    }
    await server.comeBack(tester, googleBack);
    expect(server.bodyOf('/api/auth/google')['code'], 'code-1');
  });

  testWidgets('Google：狀態不符是放太久了', (tester) async {
    final server = await open(tester);
    await server.press(tester, google);
    await server.comeBack(
      tester,
      Uri.parse('assetpilot://google-callback?code=old&state=old'),
    );
    says(LoginTrouble.googleExpired);
    expect(server.requests.where((r) => r.method == 'POST'), isEmpty);
  });

  testWidgets('Google：關掉瀏覽器後按取消，馬上可以再登入一次', (tester) async {
    final server = await open(tester);
    await server.press(tester, google);
    expect(find.textContaining('按「取消」'), findsOneWidget);
    await server.press(tester, find.text('取消'));
    expect(find.textContaining('按「取消」'), findsNothing);
    expect(find.text(LoginTrouble.googleUnfinished.title), findsNothing);

    // 取消之後瀏覽器才回來，不算數。
    await server.comeBack(tester, googleBack);
    expect(server.requests.where((r) => r.method == 'POST'), isEmpty);

    await server.press(tester, google);
    expect(server.opened, hasLength(2));
    await server.comeBack(tester, googleBack);
    expect(server.bodyOf('/api/auth/google')['code'], 'code-1');
    says(LoginTrouble.disabled);
  });

  testWidgets('Google：在 Google 的頁面按取消，回來就說沒有完成', (tester) async {
    final server = await open(tester);
    await server.press(tester, google);
    await server.comeBack(
      tester,
      Uri.parse(
        'assetpilot://google-callback?error=access_denied&state=${LoginServer.state}',
      ),
    );
    says(LoginTrouble.googleUnfinished);
    expect(server.requests.where((r) => r.method == 'POST'), isEmpty);
  });

  testWidgets('沒有取消的話，等到五分鐘也可以再按一次', (tester) async {
    final server = await open(tester);
    await server.press(tester, google);
    await tester.pump(const Duration(minutes: 5));
    await server.settle(tester);
    says(LoginTrouble.googleUnfinished);
    await server.press(tester, google);
    expect(server.opened, hasLength(2));
    // 再按一次時，上次的原因先收掉。
    expect(find.text(LoginTrouble.googleUnfinished.title), findsNothing);
  });

  testWidgets('等 Google 時改用 Passkey，只看 Passkey 的結果', (tester) async {
    final server = await open(tester);
    await server.press(tester, google);
    await server.press(tester, passkey);
    expect(find.textContaining('完成 Google 登入'), findsNothing);
    expect(find.textContaining('在瀏覽器完成確認'), findsOneWidget);
    await server.comeBack(tester, googleBack);
    expect(server.requests.where((r) => r.method == 'POST'), isEmpty);
    await server.comeBack(tester, passkeyBack);
    expect(
      server.bodyOf('/api/app/auth-ticket/exchange')['ticket'],
      'ticket-1',
    );
    says(LoginTrouble.disabled);
  });

  testWidgets('還在跟伺服器要資料時就取消，不會再打開瀏覽器', (tester) async {
    final server = await open(tester);
    final wait = server.hold = Completer<void>();
    await server.press(tester, google);
    await server.press(tester, find.text('取消'));
    wait.complete();
    await server.settle(tester);
    expect(server.opened, isEmpty);
    expect(find.text(LoginTrouble.google.title), findsNothing);
  });

  testWidgets('登入失效時說明原因；自己登出的不用', (tester) async {
    final server = LoginServer()..login = LoginServer.loggedIn();
    await open(tester, server);
    expect(find.text('登入後繼續記帳'), findsOneWidget);
    Future<void> signIn() => http.runWithClient(
      () => ApiClient.instance.exchangeAppAuthTicket('ticket-1'),
      () => server.client,
    );
    await tester.runAsync(() async {
      await signIn();
      server.lapsed = true;
      await expectLater(ApiClient.instance.me(), throwsA(isA<ApiException>()));
    });
    await tester.pumpWidget(const SizedBox());
    await open(tester, server);
    expect(find.text('登入已經失效，再登入一次就能繼續'), findsOneWidget);

    server.lapsed = false;
    await tester.runAsync(() async {
      await signIn();
      await ApiClient.instance.logout();
    });
    await tester.pumpWidget(const SizedBox());
    await open(tester, server);
    expect(find.text('登入後繼續記帳'), findsOneWidget);
  });

  testWidgets('Passkey：票券過期、瀏覽器沒打開、斷線', (tester) async {
    final server = await open(tester);
    server.login = reply({'error': 'App 登入憑證已過期或無效'}, 401);
    await server.press(tester, passkey);
    expect(server.opened.single.path, '/app/passkey-login');
    await server.comeBack(tester, passkeyBack);
    says(LoginTrouble.passkeyExpired);
    // 裝置識別碼照舊只在開瀏覽器時交出去，兌換時原樣附上。
    expect(
      server.bodyOf('/api/app/auth-ticket/exchange')['deviceNonce'],
      server.opened.single.queryParameters['deviceNonce'],
    );

    server.login = null;
    await server.press(tester, passkey);
    await server.comeBack(tester, passkeyBack);
    says(LoginTrouble.network);

    server.browser = false;
    await server.press(tester, passkey);
    says(LoginTrouble.browser);
  });

  testWidgets('登不進去？寫著第一次來怎麼辦、App 連到哪裡，沒有可以改的欄位', (tester) async {
    for (final (config, text) in [
      (loginConfig(), '請管理員先加入你的信箱'),
      (loginConfig(open: true), '就會幫你建立帳號'),
      (loginConfig(oauthRegistration: false), '目前不開放新帳號'),
      (loginConfig(google: false), '目前不開放新帳號'),
    ]) {
      final server = await open(tester, LoginServer(config: config));
      expect(find.textContaining(text), findsNothing);
      await tester.tap(find.text('登不進去？'));
      await tester.pumpAndSettle();
      expect(find.textContaining(text), findsOneWidget);
      expect(find.textContaining('asset.shao.one'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.ensureVisible(find.text('用復原碼救回帳號'));
      await tester.tap(find.text('用復原碼救回帳號'));
      await tester.pump();
      expect(server.opened.single.path, '/login/recovery');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('報讀順序：標題、說明、Passkey、Google、登不進去？', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    final labels = [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        node.label,
    ];
    final wanted = [
      'AssetPilot',
      '登入後繼續記帳',
      '使用 Passkey 登入',
      '使用 Google 登入',
      '登不進去？',
    ];
    expect([
      for (final label in labels)
        if (wanted.contains(label)) label,
    ], wanted);
    semantics.dispose();
  });
}
