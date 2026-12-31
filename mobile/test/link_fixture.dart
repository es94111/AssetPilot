// 連結與通知測試共用：把整個 App 的主畫面打開，假裝系統送來連結。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/app.dart';
import 'package:assetpilot/ledger_pages.dart';
import 'package:assetpilot/offline/offline_draft_store.dart';
import 'package:assetpilot/platform/deep_link_service.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'entry/entry_fixture.dart' show LoginServer;
import 'home/fixture.dart';
import 'plugin_mocks.dart';

/// 接收連結的服務整個程序只有一個，所以每個測試檔只能用在一個 testWidgets 裡。
class LinkedApp {
  LinkedApp(this.tester);

  final WidgetTester tester;
  final server = FakeHomeServer();
  MockStreamHandlerEventSink? _system;

  /// [initial] 是打開 App 的那個連結，Android 會一直記得它。
  /// [login] 時 App 知道是誰，這台裝置記得的設定才存得起來。
  Future<void> open({
    String? initial,
    String ledger = '',
    bool login = false,
  }) async {
    mockPlugins(tester);
    if (login) {
      FlutterSecureStorage.setMockInitialValues({
        'authCookie': 'authToken=evan',
      });
      OfflineDraftStore.overrideBackend = {};
      addTearDown(() => OfflineDraftStore.overrideBackend = null);
    }
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockStreamHandler(
        const EventChannel('com.llfbandit.app_links/events'),
        MockStreamHandler.inline(
          onListen: (_, events) {
            _system = events;
          },
        ),
      )
      ..setMockMethodCallHandler(
        const MethodChannel('com.llfbandit.app_links/messages'),
        (call) async => call.method == 'getInitialLink' ? initial : null,
      );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        const MethodChannel('com.llfbandit.app_links/messages'),
        null,
      ),
    );
    server.install();
    server.others['/api/auth/me'] = (_) => {
      'user': {'id': 'evan'},
    };
    server.books = [
      for (final (id, name, role) in const [
        ('personal:evan', '個人帳本', 'owner'),
        ('family', '家裡', 'editor'),
      ])
        {
          'id': id,
          'name': name,
          'role': role,
          'isShared': id == 'family',
          'isPersonal': id != 'family',
        },
    ];
    await ApiClient.instance.init();
    await ApiClient.instance.setActiveLedgerId(ledger);
    await DeepLinkService.instance.start();
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(400, 1600);
    addTearDown(tester.view.reset);
    await show();
  }

  /// 登入後的主畫面。再叫一次等於登出再登入。
  Future<void> show() => _start(HomeShell(onLoggedOut: () {}));

  /// 和真的 App 一樣，依有沒有登入決定是登入頁還是主畫面。
  Future<void> gate() => _start(const AuthGate());

  Future<void> _start(Widget home) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        // 每次都是新的導覽，不能還記得上一個導覽的頁面。
        navigatorObservers: [OpenPages()],
        home: home,
      ),
    );
    await settle();
  }

  /// 登入成功。登入的最後一步不經過 testClientFactory，要用 zone 換掉。
  Future<void> signIn() async {
    await tester.runAsync(
      () => http.runWithClient(
        () => ApiClient.instance.exchangeAppAuthTicket('ticket'),
        () => MockClient((_) async => LoginServer.loggedIn()),
      ),
    );
    await settle();
  }

  /// 登出要真的寫入儲存空間，只推進假的時間會停在一半。
  Future<void> written() async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settle();
  }

  Future<void> settle() async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  void send(String uri) => _system!.success(uri);

  Future<void> link(String uri) async {
    send(uri);
    await settle();
  }

  /// 過了一會兒。同一個連結在兩秒內只算一次，用的是真的時間。
  Future<void> later() => tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 2100)),
  );

  int _taps = 0;

  /// 點一則通知。每一則的時間不同，和手機上一樣。
  Future<void> tap(String target) =>
      link('assetpilot://notification/$target?tap=${++_taps}');

  NavigatorState get navigator =>
      tester.state<NavigatorState>(find.byType(Navigator).first);

  Future<void> back() async {
    navigator.pop();
    await settle();
  }

  /// 包含被蓋住的，總共有幾個 [page]。
  int count(Type page) =>
      find.byType(page, skipOffstage: false).evaluate().length;
}
