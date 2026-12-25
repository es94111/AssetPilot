// 8.1.0 審查：Google 回呼收緊之後，正常會收到的網址都要能完成登入。
import 'package:assetpilot/screens/login_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'entry_fixture.dart';

const _state = LoginServer.state;
const _https = 'https://asset.shao.one/app/google-callback';

void main() {
  final google = find.text('使用 Google 登入');

  Future<LoginServer> open(WidgetTester tester) async {
    final server = LoginServer()..install(tester);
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
    await server.press(tester, google);
    return server;
  }

  Iterable<Object> posts(LoginServer server) =>
      server.requests.where((r) => r.method == 'POST');

  for (final (name, link) in [
    (
      'App Link 帶 Google 的其他欄位',
      '$_https?state=$_state&iss=https%3A%2F%2Faccounts.google.com&code=code-1&scope=email+profile+openid&authuser=0&prompt=none',
    ),
    ('App Link 寫出預設的連接埠', 'https://asset.shao.one:443/app/google-callback?code=code-1&state=$_state'),
    ('自訂 scheme', 'assetpilot://google-callback?code=code-1&state=$_state'),
    ('自訂 scheme 多一個斜線', 'assetpilot://google-callback/?code=code-1&state=$_state'),
    ('App Link 結尾有空的 #', '$_https?code=code-1&state=$_state#'),
  ]) {
    testWidgets('8.1.0：$name', (tester) async {
      final server = await open(tester);
      await server.comeBack(tester, Uri.parse(link));
      expect(posts(server), hasLength(1), reason: '回呼被忽略，畫面會一直等到五分鐘逾時');
      expect(server.bodyOf('/api/auth/google')['code'], 'code-1');
      expect(
        server.bodyOf('/api/auth/google')['redirect_uri'],
        'https://asset.shao.one/app/google-callback',
      );
    });
  }

  testWidgets('8.1.0：在 Google 按取消，App Link 帶回 error', (tester) async {
    final server = await open(tester);
    await server.comeBack(
      tester,
      Uri.parse('$_https?error=access_denied&state=$_state'),
    );
    expect(posts(server), isEmpty);
    expect(find.textContaining('完成後會回到這裡'), findsNothing);
  });

  testWidgets('8.1.0：別的網域、連接埠與協定不算數', (tester) async {
    final server = await open(tester);
    for (final link in [
      'https://www.asset.shao.one/app/google-callback?code=x&state=$_state',
      'https://asset.shao.one:8443/app/google-callback?code=x&state=$_state',
      'http://asset.shao.one/app/google-callback?code=x&state=$_state',
      'https://asset.shao.one@evil.invalid/app/google-callback?code=x&state=$_state',
    ]) {
      await server.comeBack(tester, Uri.parse(link));
    }
    expect(posts(server), isEmpty);
    await server.comeBack(tester, googleBack);
    expect(posts(server), hasLength(1));
  });

  testWidgets('8.1.0：由最初喚起 App 的連結帶回登入結果', (tester) async {
    final server = LoginServer()..install(tester);
    var asked = 0;
    const channel = MethodChannel('com.llfbandit.app_links/messages');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'getInitialLink') return null;
      // 第一次是上次登入留下的，開瀏覽器之後才是這一次的。
      return ++asked == 1
          ? 'assetpilot://google-callback?code=old&state=old'
          : '$googleBack';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: LoginScreen(onLoggedIn: () {}),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await server.press(tester, google);
    await server.settle(tester);
    expect(asked, greaterThanOrEqualTo(2));
    expect(server.bodyOf('/api/auth/google')['code'], 'code-1');
  });
}
