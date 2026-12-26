// 在 App 裡綁定 Google：要先確認是本人，state 只給綁定用，沒收到回應不能說失敗。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/settings/confirm_identity.dart';
import 'package:assetpilot/screens/settings/link_google.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../entry/entry_fixture.dart';
import '../ui/tx_fixture.dart' show reply;

void main() {
  final go = find.text('選擇 Google 帳號');
  late LoginServer server;
  late List<bool> results;
  var unsure = 0;

  Future<void> open(WidgetTester tester, {String proof = 'none'}) async {
    server = LoginServer()..install(tester);
    server.others['/api/auth/google/state'] = (request) {
      expect(request.url.queryParameters['purpose'], 'link');
      return reply({
        'state': LoginServer.state,
        'bindingToken': 'b',
        'reauth': proof,
      });
    };
    server.others['/api/account/link-google'] = (_) =>
        reply({'success': true, 'avatarUrl': ''});
    FlutterSecureStorage.setMockInitialValues({'authCookie': 'authToken=me'});
    await tester.runAsync(ApiClient.instance.init);
    addTearDown(() => confirmIdentity = askIdentity);
    results = [];
    unsure = 0;
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => results.add(
                await linkGoogle(context, onUnsure: () => unsure++),
              ),
              child: const Text('打開'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打開'));
    await tester.pumpAndSettle();
  }

  int states() => server.requests
      .where((r) => r.url.path == '/api/auth/google/state')
      .length;

  testWidgets('綁好：送出授權碼與同一個 state，登入不變', (tester) async {
    await open(tester);
    await server.press(tester, go);
    expect(server.opened.single.queryParameters['state'], LoginServer.state);
    await server.comeBack(tester, googleBack);
    await tester.pumpAndSettle();
    expect(results, [true]);
    expect(server.bodyOf('/api/account/link-google'), {
      'code': 'code-1',
      'redirect_uri': 'https://asset.shao.one/app/google-callback',
      'state': LoginServer.state,
    });
    expect(ApiClient.instance.mediaHeaders()['Cookie'], 'authToken=me');
    expect(
      server.requests.where((r) => r.url.path == '/api/auth/google'),
      isEmpty,
      reason: '這是綁定，不是登入',
    );
  });

  testWidgets('要先確認身分：確認後重新拿 state，沒通過就不打開瀏覽器', (tester) async {
    await open(tester, proof: 'passkey');
    var yes = false;
    confirmIdentity = (_) async => yes;
    await server.press(tester, go);
    expect(server.opened, isEmpty);
    expect(states(), 1);
    yes = true;
    await server.press(tester, go);
    expect(server.opened, hasLength(1));
    expect(states(), 3);
  });

  testWidgets('伺服器拒絕：照它說的顯示，可以再試', (tester) async {
    await open(tester);
    server.others['/api/account/link-google'] = (_) =>
        reply({'error': '此 Google 帳號已被其他使用者綁定'}, 400);
    await server.press(tester, go);
    await server.comeBack(tester, googleBack);
    await tester.pumpAndSettle();
    expect(find.text('此 Google 帳號已被其他使用者綁定'), findsOneWidget);
    expect(unsure, 0);
    expect(results, isEmpty);
    expect(go.hitTestable(), findsOneWidget);
  });

  testWidgets('沒收到回應：說不確定，並重讀現在的樣子', (tester) async {
    await open(tester);
    server.others['/api/account/link-google'] = (_) =>
        throw http.ClientException('lost');
    await server.press(tester, go);
    await server.comeBack(tester, googleBack);
    await tester.pumpAndSettle();
    expect(unsure, 1);
    expect(find.textContaining('沒有綁定成功'), findsNothing);
  });

  testWidgets('還沒送出就連不上：確定沒有改，不說不確定', (tester) async {
    await open(tester);
    server.others['/api/auth/google/state'] = (_) =>
        throw http.ClientException('offline');
    await server.press(tester, go);
    await tester.pumpAndSettle();
    expect(find.textContaining('什麼都沒有改'), findsOneWidget);
    expect(find.textContaining('不確定'), findsNothing);
    expect(unsure, 0);
    expect(server.opened, isEmpty);
  });

  testWidgets('取消：不送出，之後才回來的也不算', (tester) async {
    await open(tester);
    await server.press(tester, go);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await server.comeBack(tester, googleBack);
    await tester.pumpAndSettle();
    expect(server.requests.where((r) => r.method == 'POST'), isEmpty);
    expect(results, isEmpty);
  });

  testWidgets('送出授權碼以後才關掉：其實綁好了，要重讀現在的樣子', (tester) async {
    await open(tester);
    final hold = Completer<void>();
    server.others['/api/account/link-google'] = (_) async {
      await hold.future;
      return reply({'success': true, 'avatarUrl': ''});
    };
    await server.press(tester, go);
    await server.comeBack(tester, googleBack);
    await tester.tap(find.text('取消'));
    await tester.pump();
    expect(unsure, 0);
    hold.complete();
    await server.settle(tester);
    expect(unsure, 1);
  });

  testWidgets('瀏覽器打不開、逾時：說原因', (tester) async {
    await open(tester);
    server.browser = false;
    await server.press(tester, go);
    expect(find.textContaining('瀏覽器沒有打開'), findsOneWidget);
    server.browser = true;
    await server.press(tester, go);
    await tester.pump(const Duration(minutes: 5, seconds: 1));
    await server.settle(tester);
    expect(find.textContaining('沒有綁定成功'), findsOneWidget);
    expect(unsure, 0, reason: '還沒送出，確定沒有綁');
  });
}
