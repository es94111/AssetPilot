import 'dart:async';
import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/apple_auth.dart';
import 'package:assetpilot/platform/app_link_service.dart';
import 'package:assetpilot/platform/platform_info.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('assetpilot/apple_auth');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final api = ApiClient.instance;
  final requests = <http.Request>[];
  var signedInAs = 'owner';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    signedInAs = 'owner';
    requests.clear();
    PlatformInfo.override = AppPlatform.ios;
    FlutterSecureStorage.setMockInitialValues({'authCookie': 'authToken=old'});
    await api.init();
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'signIn');
      expect(call.arguments['nonce'], 'test-nonce');
      return {
        'identityToken': 'test-token',
        'authorizationCode': 'test-code',
        'fullName': 'Demo Person',
      };
    });
    ApiClient.testClientFactory = () => MockClient((req) async {
      requests.add(req);
      switch (req.url.path) {
        case '/api/auth/apple/state':
          return http.Response(
            jsonEncode({
              'state': 'test-state',
              'bindingToken': 'test-binding',
              'nonce': 'test-nonce',
            }),
            200,
          );
        case '/api/account/link-apple':
          return http.Response('{}', 200);
        case '/api/auth/apple':
          return http.Response(
            jsonEncode({
              'user': {'id': signedInAs},
            }),
            200,
            headers: {'set-cookie': 'authToken=new; Path=/'},
          );
        default:
          return http.Response('{}', 200);
      }
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    PlatformInfo.override = null;
    ApiClient.testClientFactory = null;
    FlutterSecureStorage.setMockInitialValues({});
    await api.init();
  });

  test('Apple 綁定保留原 state 欄位並傳送一次性授權碼', () async {
    await AppleAuth.link(clientId: 'test.bundle', baseUrl: api.baseUrl);
    expect(requests.first.url.queryParameters['flow'], 'link');
    expect(jsonDecode(requests.last.body), {
      'identityToken': 'test-token',
      'authorizationCode': 'test-code',
      'state': 'test-state',
      'bindingToken': 'test-binding',
    });
  });

  test('Apple 重新確認帶入 sameUser 並拒絕另一個帳號', () async {
    signedInAs = 'another';
    final revoked = Completer<http.Request>();
    await http.runWithClient(
      () => expectLater(
        AppleAuth.signIn(
          clientId: 'test.bundle',
          baseUrl: api.baseUrl,
          renewal: api.renewal('owner')!,
        ),
        throwsA(isA<OtherAccount>()),
      ),
      () => MockClient((request) async {
        revoked.complete(request);
        return http.Response('{}', 200);
      }),
    );
    final droppedSession = await revoked.future;
    expect(droppedSession.url.path, '/api/auth/logout');
    expect(droppedSession.headers['Cookie'], 'authToken=new');
    expect(requests.first.url.queryParameters['flow'], 'login');
    final login = requests.singleWhere((r) => r.url.path == '/api/auth/apple');
    expect(jsonDecode(login.body), {
      'identityToken': 'test-token',
      'authorizationCode': 'test-code',
      'state': 'test-state',
      'bindingToken': 'test-binding',
      'fullName': 'Demo Person',
      'sameUser': 'owner',
    });
    expect(api.renewal('owner'), isNotNull);
  });

  test('Apple-only 同帳號重新確認後可送出既有刪除帳號要求', () async {
    final revoked = Completer<void>();
    await http.runWithClient(
      () => AppleAuth.signIn(
        clientId: 'test.bundle',
        baseUrl: api.baseUrl,
        renewal: api.renewal('owner')!,
      ),
      () => MockClient((request) async {
        expect(request.url.path, '/api/auth/logout');
        expect(request.headers['Cookie'], 'authToken=old');
        revoked.complete();
        return http.Response('{}', 200);
      }),
    );
    await revoked.future;
    await api.deleteMyAccount(confirmEmail: 'owner@example.invalid');
    final remove = requests.singleWhere(
      (r) => r.url.path == '/api/account/settings/delete',
    );
    expect(remove.method, 'DELETE');
    expect(remove.headers['Cookie'], 'authToken=new');
    expect(jsonDecode(remove.body), {'confirmEmail': 'owner@example.invalid'});
    expect(api.isLoggedIn, isFalse);
  });

  test('取消 Apple 授權後不送出登入請求', () async {
    final cancelled = Completer<void>();
    messenger.setMockMethodCallHandler(channel, (_) async {
      cancelled.complete();
      await cancelled.future;
      return {'identityToken': 'test-token', 'authorizationCode': 'test-code'};
    });
    await expectLater(
      AppleAuth.signIn(
        clientId: 'test.bundle',
        baseUrl: api.baseUrl,
        cancelled: cancelled.future,
      ),
      throwsA(isA<SignInCancelled>()),
    );
    expect(requests.map((r) => r.url.path), ['/api/auth/apple/state']);
  });
}
