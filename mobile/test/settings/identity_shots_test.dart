// 確認是本人、復原碼與綁定 Google 的圖。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/platform/file_exchange.dart';
import 'package:assetpilot/screens/security_screens.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../plugin_mocks.dart';
import '../ui/shots.dart' show Device;
import 'settings_fixture.dart';
import 'settings_shots_test.dart' show draw, tapText;

const _looks = [
  (Device.iphone, Brightness.light, 1.0),
  (Device.android, Brightness.dark, 1.0),
  (Device.tablet, Brightness.light, 1.0),
  (Device.narrow, Brightness.light, 2.0),
];

void main() {
  late SettingsServer server;
  setUp(() async {
    server = SettingsServer();
    await server.install();
    await ApiClient.instance.init();
  });
  tearDown(() => FileExchange.instance = PhoneFileExchange());

  Future<void> shots(WidgetTester tester, String name, List<String> steps) =>
      draw(
        tester,
        name,
        () => AccountSecurityScreen(onLoggedOut: () {}),
        _looks,
        act: () async {
          for (final step in steps) {
            if (find.text(step).evaluate().isEmpty) {
              await tester.scrollUntilVisible(
                find.text(step),
                300,
                scrollable: find.byType(Scrollable).first,
              );
            }
            await tapText(tester, step);
            // 瀏覽器打不開的結果要在真的時間裡才會回來。
            for (var i = 0; i < 6; i++) {
              await tester.runAsync(() => Future<void>.delayed(Duration.zero));
              await tester.pump(const Duration(milliseconds: 50));
            }
          }
        },
      );

  /// 瀏覽器一直沒有回來。
  void browser(WidgetTester tester, {required bool opens}) {
    mockPlugins(tester);
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      launcher,
      (_) async => opens,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        launcher,
        null,
      ),
    );
  }

  testWidgets('先確認是你本人', (tester) async {
    server.staleLogin = true;
    browser(tester, opens: true);
    await shots(tester, 'confirm', ['換一批新的']);
    await shots(tester, 'confirm-wait', ['換一批新的', '用 Passkey 確認']);
    browser(tester, opens: false);
    await shots(tester, 'confirm-problem', ['換一批新的', '用 Google 確認']);
  });

  testWidgets('復原碼', (tester) async {
    await shots(tester, 'codes-again', ['換一批新的']);
    await shots(tester, 'codes', ['換一批新的', '換一批新的']);
    await shots(tester, 'codes-wait', ['換一批新的', '換一批新的', '我存好了']);
  });

  testWidgets('綁定 Google', (tester) async {
    server.user = {...server.user, 'googleLinked': false};
    browser(tester, opens: true);
    await shots(tester, 'link-google', ['綁定 Google 帳號', '選擇 Google 帳號']);
  });
}
