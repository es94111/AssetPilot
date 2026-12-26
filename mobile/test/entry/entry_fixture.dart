// 登入頁測試用的假伺服器與假瀏覽器。回應的欄位照 asset_openapi.yaml 與 server/internal。
import 'dart:async';
import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/platform/app_link_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../plugin_mocks.dart';
import '../ui/tx_fixture.dart' show Json, reply;

/// `/api/config`。預設開了 Google，新的人要先由管理員加入信箱。
Json loginConfig({
  bool google = true,
  bool open = false,
  bool oauthRegistration = true,
}) => {
  'googleClientId': google ? 'client.apps.googleusercontent.com' : null,
  'googleCodeFlow': google,
  'turnstileSiteKey': null,
  'turnstileEnabled': false,
  'turnstileVerificationEnabled': false,
  'appleClientId': null,
  'appleEnabled': false,
  'registrationEnabled': open,
  'oauthRegistrationEnabled': oauthRegistration,
  'publicRegistration': open,
  'allowlistEnabled': !open,
};

class LoginServer {
  LoginServer({Json? config}) : config = config ?? loginConfig();

  /// null 是連不上。
  Json? config;

  /// 登入（Google 或票券）的回答。null 是連不上。
  http.Response? login = reply({'error': '帳號已停用，請聯繫管理員'}, 403);

  /// 這個帳號的帳本已經有幾筆。
  int transactions = 0;

  /// 登入成功的回答，登入資料放在 Cookie。
  static http.Response loggedIn() => http.Response(
    jsonEncode({'user': _user, 'currentLogin': <String, Object>{}}),
    200,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'set-cookie': 'authToken=token-1; Path=/; HttpOnly; Secure',
    },
  );

  static const _user = {
    'id': 'user-1',
    'email': 'user@example.com',
    'displayName': 'User',
    'isAdmin': false,
  };

  /// 要登入資料時，先等這個完成。
  Completer<void>? hold;

  /// 伺服器不再承認之前的登入。
  bool lapsed = false;

  /// 瀏覽器打不打得開。
  bool browser = true;
  final opened = <Uri>[];
  final requests = <http.Request>[];

  /// 先看這裡有沒有指定的回答。
  final others = <String, FutureOr<http.Response> Function(http.Request)>{};

  static const state = 'state-1';

  late final client = MockClient((request) async {
    requests.add(request);
    http.Response offline() =>
        throw http.ClientException('Failed host lookup', request.url);
    if (others[request.url.path] case final other?) return other(request);
    if (request.url.path == '/api/auth/google/state') await hold?.future;
    return switch (request.url.path) {
      '/api/config' => config == null ? offline() : reply(config),
      '/api/auth/google/state' => reply({
        'state': state,
        'bindingToken': 'binding',
      }),
      '/api/auth/google' ||
      '/api/app/auth-ticket/exchange' => login ?? offline(),
      '/api/auth/me' =>
        lapsed ? reply({'error': '未登入'}, 401) : reply({'user': _user}),
      '/api/auth/logout' => reply({'ok': true}),
      '/api/transactions' => reply({
        'data': <Object>[],
        'total': transactions,
        'page': 1,
        'limit': 1,
        'totalPages': transactions,
      }),
      _ => reply({'error': '沒有這個路徑 ${request.url.path}'}, 404),
    };
  });

  /// 接上假的外掛。每個測試開頭呼叫一次。
  void install(WidgetTester tester) {
    mockPlugins(tester);
    ApiClient.testClientFactory = () => client;
    addTearDown(() => ApiClient.testClientFactory = null);
    final messenger = tester.binding.defaultBinaryMessenger;
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    messenger.setMockMethodCallHandler(launcher, (call) async {
      if (call.method == 'launch') {
        opened.add(Uri.parse('${(call.arguments as Map)['url']}'));
      }
      return browser;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
  }

  /// 按下 [button]。登入的最後一步不經過 testClientFactory，要用 zone 換掉。
  Future<void> press(WidgetTester tester, Finder button) async {
    await http.runWithClient(() async {
      await tester.ensureVisible(button);
      await tester.tap(button);
      await settle(tester);
    }, () => client);
  }

  /// 讀設定、開瀏覽器、送出各要等一輪。取消監聽是在真正的時間裡完成的，
  /// 只推進假的時間會卡住。
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  /// 瀏覽器完成以後，用連結回到 App。
  Future<void> comeBack(WidgetTester tester, Uri link) async {
    await tester.runAsync(AppLinkService.instance.start);
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'com.llfbandit.app_links/events',
      const StandardMethodCodec().encodeSuccessEnvelope('$link'),
      (_) {},
    );
    await settle(tester);
  }

  Json bodyOf(String path) =>
      jsonDecode(requests.lastWhere((r) => r.url.path == path).body) as Json;
}

final googleBack = Uri.parse(
  'assetpilot://google-callback?code=code-1&state=${LoginServer.state}',
);
final passkeyBack = Uri.parse('assetpilot://auth-ticket?ticket=ticket-1');
