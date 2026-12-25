// 第 73 次審查：登入。每個測試證明一個問題，修好後應該全部通過。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/login_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'entry/entry_fixture.dart';

void main() {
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
    return server;
  }

  testWidgets('正在換登入資料時按了取消：不能之後又自己登入進去', (tester) async {
    final server = await open(tester);
    final gate = Completer<void>();
    final slow = _Gate(server.client, gate.future);
    // 之後的登入請求走比較慢的伺服器。
    await http.runWithClient(() async {
      await tester.tap(find.text('使用 Google 登入'));
      await server.settle(tester);
    }, () => slow);
    server.login = LoginServer.loggedIn();
    await server.comeBack(tester, googleBack);
    expect(find.text('取消'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await server.settle(tester);
    expect(find.text('取消'), findsNothing);
    gate.complete();
    await server.settle(tester);
    final loggedIn = ApiClient.instance.isLoggedIn;
    await tester.runAsync(ApiClient.instance.logout);
    expect(loggedIn, isFalse, reason: '畫面說已經取消，卻用那個帳號登入了');
  });

  testWidgets('Android 等 Passkey 時 App 被關掉再打開：舊的票券不能讓之後每次都失敗', (
    tester,
  ) async {
    final server = await open(tester);
    // App 是被上一次的票券連結打開的。Android 的 initial link 整個執行期間都在。
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.llfbandit.app_links/messages'),
      (call) async => call.method == 'getInitialLink'
          ? 'assetpilot://auth-ticket?ticket=stale'
          : null,
    );
    await server.press(tester, find.text('使用 Passkey 登入'));
    expect(
      server.requests.where((r) => r.method == 'POST'),
      isEmpty,
      reason: '瀏覽器還沒回來，就拿上一次的票券去換，一定失敗',
    );
    await server.comeBack(tester, passkeyBack);
    expect(
      server.bodyOf('/api/app/auth-ticket/exchange')['ticket'],
      'ticket-1',
    );
  });
}

/// 換登入資料的回應晚一點才到。
class _Gate extends http.BaseClient {
  _Gate(this.inner, this.wait);

  final http.Client inner;
  final Future<void> wait;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.path == '/api/auth/google') await wait;
    return inner.send(request);
  }
}
