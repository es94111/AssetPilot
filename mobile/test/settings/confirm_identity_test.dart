// 做危險的事之前先確認是本人：換成新的登入，但不能登出、換人，或動到現在的帳本。
import 'dart:async';
import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/platform/notification_capture.dart';
import 'package:assetpilot/platform/platform_info.dart';
import 'package:assetpilot/screens/settings/confirm_identity.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../entry/entry_fixture.dart';
import '../ui/tx_fixture.dart' show reply;

void main() {
  final api = ApiClient.instance;
  final passkey = find.text('用 Passkey 確認');
  final google = find.text('用 Google 確認');
  late LoginServer server;
  late List<Object?> answers;
  late int signOuts;

  http.Response loggedIn(String token, {String id = 'user-1'}) => http.Response(
    jsonEncode({
      'user': {'id': id},
    }),
    200,
    headers: {'set-cookie': 'authToken=$token; Path=/; HttpOnly'},
  );

  String? cookie() => api.mediaHeaders()['Cookie'];

  /// 請伺服器登出的是哪些登入。
  List<String?> revoked() => [
    for (final r in server.requests)
      if (r.url.path == '/api/auth/logout') r.headers['Cookie'],
  ];

  Future<void> open(
    WidgetTester tester, {
    String? need = 'passkey',
    bool googleLinked = true,
    Size size = const Size(390, 844),
    double text = 1,
    bool mailbox = false,
  }) async {
    server = LoginServer()..install(tester);
    server.others['/api/account/passkey/challenge'] = (_) =>
        reply({'key': 'k', 'challenge': 'c', 'reauth': ?need});
    server.others['/api/auth/me'] = (_) => reply({
      'user': {
        'id': 'user-1',
        'email': 'user@example.com',
        'displayName': 'User',
        'googleLinked': googleLinked,
      },
    });
    server.login = loggedIn('new');
    FlutterSecureStorage.setMockInitialValues({'authCookie': 'authToken=old'});
    await tester.runAsync(api.init);
    await tester.runAsync(() => api.setActiveLedgerId('shared:home'));
    addTearDown(() => tester.runAsync(() => api.setActiveLedgerId('')));
    answers = [];
    signOuts = 0;
    void count() => signOuts++;
    api.authState.addListener(count);
    addTearDown(() => api.authState.removeListener(count));
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                const TextField(key: ValueKey('draft')),
                TextButton(
                  onPressed: () async => answers.add(
                    await (mailbox ? confirmMailbox : confirmIdentity)(context),
                  ),
                  child: const Text('危險的事'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byKey(const ValueKey('draft')), '填到一半');
    await tester.tap(find.text('危險的事'));
    await tester.pumpAndSettle();
  }

  void expectSameLogin() {
    expect(api.isLoggedIn, isTrue);
    expect(cookie(), 'authToken=old');
    expect(signOuts, 0);
  }

  testWidgets('五分鐘內登入過：直接通過，不出現畫面', (tester) async {
    await open(tester, need: 'none');
    expect(answers, [true]);
    expect(find.text('先確認是你本人'), findsNothing);
  });

  testWidgets('舊伺服器沒有說要怎麼確認：照樣送出，由伺服器檢查', (tester) async {
    await open(tester, need: null);
    expect(answers, [true]);
  });

  testWidgets('Passkey：換成新的登入、撤銷舊的，其他都不變', (tester) async {
    await open(tester);
    expect(find.text('user@example.com'), findsOneWidget);
    final logins = api.loginCount;
    await server.press(tester, passkey);
    expect(server.opened.single.path, '/app/passkey-login');
    expect(find.textContaining('請在瀏覽器完成確認'), findsOneWidget);
    await http.runWithClient(
      () => server.comeBack(tester, passkeyBack),
      () => server.client,
    );
    await tester.pumpAndSettle();
    expect(answers, [true]);
    expect(cookie(), 'authToken=new');
    expect(
      await const FlutterSecureStorage().read(key: 'authCookie'),
      'authToken=new',
      reason: '下次打開 App 要用新的',
    );
    expect(revoked(), ['authToken=old']);
    expect(signOuts, 0, reason: '畫面不能回到登入頁');
    expect(api.loginCount, logins, reason: '還是同一個人，正在存的內容要繼續');
    expect(api.activeLedgerId, 'shared:home');
    expect(find.text('填到一半'), findsOneWidget);
    // 交換票券時附上只有這個 App 知道的代碼，攔截到連結的人換不到。
    expect(
      server.bodyOf('/api/app/auth-ticket/exchange')['deviceNonce'],
      server.opened.single.queryParameters['deviceNonce'],
    );
  });

  testWidgets('Google：先選好原本的帳號', (tester) async {
    await open(tester, need: 'login');
    expect(passkey, findsNothing);
    await server.press(tester, google);
    expect(
      server.opened.single.queryParameters['login_hint'],
      'user@example.com',
    );
    await server.comeBack(tester, googleBack);
    await tester.pumpAndSettle();
    expect(answers, [true]);
    expect(cookie(), 'authToken=new');
    final sent = server.requests.lastWhere(
      (r) => r.url.path == '/api/auth/google',
    );
    expect((jsonDecode(sent.body) as Map)['sameUser'], 'user-1');
  });

  testWidgets('選到沒用過的 Google 帳號：伺服器拒絕，不會多一個帳號或登入', (tester) async {
    await open(tester, need: 'login');
    server.login = reply({
      'error': '這個 Google 帳號不是現在登入的帳號',
      'code': 'other_account',
    }, 409);
    await server.press(tester, google);
    await server.comeBack(tester, googleBack);
    await tester.pumpAndSettle();
    expect(find.text('剛才登入的是另一個帳號'), findsOneWidget);
    expect(answers, isEmpty);
    expect(revoked(), isEmpty, reason: '沒有登入，就沒有東西要撤銷');
    expectSameLogin();
  });

  testWidgets('沒有綁定 Google 的人看不到 Google', (tester) async {
    await open(tester, googleLinked: false);
    expect(passkey, findsOneWidget);
    expect(google, findsNothing);
  });

  testWidgets('證明信箱：剛登入過也要用 Google，Passkey 不算；不用登出', (tester) async {
    await open(tester, need: 'none', mailbox: true);
    expect(answers, isEmpty);
    expect(passkey, findsNothing);
    await server.press(tester, google);
    await server.comeBack(tester, googleBack);
    await tester.pumpAndSettle();
    expect(answers, [true]);
    expect(cookie(), 'authToken=new');
    expect(signOuts, 0);
    expect(find.text('填到一半'), findsOneWidget);
  });

  testWidgets('證明信箱：沒有綁 Google 或 Apple 的人要改用別的辦法', (tester) async {
    await open(tester, googleLinked: false, mailbox: true);
    expect(answers, [null]);
    expect(find.text('先確認是你本人'), findsNothing);
    expectSameLogin();
  });

  testWidgets('登入成別人：撤銷那一個，App 還是原本的帳號', (tester) async {
    await open(tester);
    server.login = loggedIn('other', id: 'user-2');
    await server.press(tester, passkey);
    await server.comeBack(tester, passkeyBack);
    await tester.pumpAndSettle();
    expect(find.text('剛才登入的是另一個帳號'), findsOneWidget);
    expect(find.textContaining('請改用 user@example.com'), findsOneWidget);
    expect(answers, isEmpty, reason: '可以在這裡再確認一次');
    expect(revoked(), ['authToken=other']);
    expectSameLogin();
    server.login = loggedIn('new');
    await server.press(tester, passkey);
    await server.comeBack(tester, passkeyBack);
    await tester.pumpAndSettle();
    expect(answers, [true]);
  });

  testWidgets('按取消或關掉面板：不通過，也不登出', (tester) async {
    await open(tester);
    await server.press(tester, passkey);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(passkey, findsOneWidget);
    expect(find.text('取消'), findsNothing);
    await tester.tap(find.byTooltip('關閉'));
    await tester.pumpAndSettle();
    expect(answers, [false]);
    expectSameLogin();
    // 取消以後才從瀏覽器回來，不能偷偷換掉。
    await server.comeBack(tester, passkeyBack);
    expectSameLogin();
  });

  testWidgets('換登入換到一半關掉面板：拿到的新登入要撤銷', (tester) async {
    await open(tester);
    final gate = Completer<void>();
    server.others['/api/app/auth-ticket/exchange'] = (_) async {
      await gate.future;
      return loggedIn('late');
    };
    await server.press(tester, passkey);
    await server.comeBack(tester, passkeyBack);
    await tester.tap(find.byTooltip('關閉'));
    await tester.pumpAndSettle();
    gate.complete();
    await server.settle(tester);
    expect(answers, [false]);
    expect(revoked(), ['authToken=late']);
    expectSameLogin();
  });

  testWidgets('等瀏覽器時登出了：不能又把人登入回來', (tester) async {
    await open(tester);
    await server.press(tester, passkey);
    await tester.runAsync(api.logout);
    await tester.pump();
    await server.comeBack(tester, passkeyBack);
    await tester.pumpAndSettle();
    expect(api.isLoggedIn, isFalse);
    expect(revoked().last, 'authToken=new');
  });

  testWidgets('瀏覽器打不開、逾時、伺服器拒絕：說原因，還是原本的登入', (tester) async {
    await open(tester);
    server.browser = false;
    await server.press(tester, passkey);
    expect(find.text('瀏覽器沒有打開'), findsOneWidget);
    server.browser = true;
    await server.press(tester, passkey);
    await tester.pump(const Duration(minutes: 5, seconds: 1));
    await server.settle(tester);
    expect(find.text('Passkey 登入沒有完成'), findsOneWidget);
    expect(find.textContaining('登不進去'), findsNothing, reason: '這裡沒有那一項');
    server.login = reply({'error': 'App 登入憑證已過期或無效'}, 401);
    await server.press(tester, passkey);
    await server.comeBack(tester, passkeyBack);
    await tester.pumpAndSettle();
    expect(find.text('這次登入放太久了'), findsOneWidget);
    expect(answers, isEmpty);
    expectSameLogin();
  });

  testWidgets('讀不到要怎麼確認：說原因，再試一次就能繼續', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('關閉'));
    await tester.pumpAndSettle();
    answers.clear();
    final normal = server.others['/api/auth/me']!;
    server.others['/api/auth/me'] = (_) => reply({'error': '壞了'}, 500);
    await tester.tap(find.text('危險的事'));
    await tester.pumpAndSettle();
    expect(find.text('還不能確認身分'), findsOneWidget);
    expect(passkey, findsNothing);
    server.others['/api/auth/me'] = normal;
    await tester.tap(find.text('再試一次'));
    await tester.pumpAndSettle();
    expect(passkey, findsOneWidget);
    expect(answers, isEmpty);
  });

  testWidgets('手機存不下新的登入：這次通過，舊的留著，下次打開不會被登出', (tester) async {
    await open(tester);
    await server.press(tester, passkey);
    // 寫進去會丟出例外的儲存空間。
    FlutterSecureStorage.setMockInitialValues(
      Map.unmodifiable({'authCookie': 'authToken=old'}),
    );
    await server.comeBack(tester, passkeyBack);
    await tester.pumpAndSettle();
    expect(answers, [true]);
    expect(revoked(), isEmpty);
  });

  testWidgets('字級 200%、寬 360：看得完也按得到', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester, size: const Size(360, 640), text: 2);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(google);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    semantics.dispose();
  });

  testWidgets('手機通知與付款通知擷取跟著換到新的登入，不用重新打開', (tester) async {
    await open(tester, need: 'none');
    PlatformInfo.override = AppPlatform.ios;
    addTearDown(() => PlatformInfo.override = null);
    final saved = await SharedPreferences.getInstance();
    await saved.setBool('assetpilot.push.user-1', true);
    final native = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    const push = MethodChannel('assetpilot/push');
    const capture = MethodChannel('assetpilot/notification_capture');
    messenger
      ..setMockMethodCallHandler(push, (call) async {
        native.add('push ${call.method}');
        return call.method == 'status' ? 'granted' : 'phone-token';
      })
      ..setMockMethodCallHandler(capture, (call) async {
        native.add(
          'capture ${call.method} ${(call.arguments as Map)['token']}',
        );
        return true;
      });
    addTearDown(() {
      messenger
        ..setMockMethodCallHandler(push, null)
        ..setMockMethodCallHandler(capture, null);
      NotificationCapturePlatform.snapshot.value =
          const NotificationCaptureSnapshot();
    });
    NotificationCapturePlatform.snapshot.value =
        NotificationCaptureSnapshot.fromMap(const {
          'ownerId': 'user-1',
          'revision': 'r1',
        });
    server.others['/api/push/device'] = (r) =>
        reply({'ios': true, 'android': true, 'registered': false});
    var revision = 'r1';
    server.others['/api/app/notification-capture'] = (r) => reply({
      'revision': revision,
      'sources': <Object>[],
      if (r.method == 'PUT') 'token': 'grant-2',
    });

    Future<void> renew(String token) async {
      server.requests.clear();
      native.clear();
      server.login = loggedIn(token);
      await http.runWithClient(
        () => api.exchangeAppAuthTicket('t', renewal: api.renewal('user-1')),
        () => server.client,
      );
      await server.settle(tester);
    }

    await renew('new');
    expect(revoked(), ['authToken=old']);
    expect(native, contains('push register'));
    expect(native, contains('capture enable grant-2'));
    final puts = server.requests.where((r) => r.method == 'PUT');
    expect(puts, hasLength(2));
    for (final put in puts) {
      expect(put.headers['Cookie'], 'authToken=new', reason: put.url.path);
    }
    // 規定改過：要本人重新同意，不能替他打開。
    revision = 'r2';
    await renew('newer');
    expect(native.where((call) => call.startsWith('capture')), isEmpty);
  });
}
