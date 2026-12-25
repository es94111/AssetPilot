// 啟動畫面與登入頁的各種樣子。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'package:assetpilot/screens/entry/entry_sky.dart';
import 'package:assetpilot/screens/login_screen.dart';
import 'package:assetpilot/screens/splash_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart';
import '../ui/tx_fixture.dart' show reply;
import 'entry_fixture.dart';

const _light = Brightness.light;
const _dark = Brightness.dark;
const wide = Device('land', TargetPlatform.iOS, Size(1112, 834), 24, 20);
const large = Device('w430', TargetPlatform.iOS, Size(430, 932), 59, 34);
const sideways = Device('side', TargetPlatform.android, Size(844, 390), 24, 0);

void main() {
  void at(int hour, [int minute = 0]) {
    entryClock = () => DateTime(2026, 12, 24, hour, minute);
    addTearDown(() => entryClock = DateTime.now);
  }

  Future<void> shot(
    WidgetTester tester,
    String name,
    Device device, {
    LoginServer? server,
    Brightness brightness = _light,
    double scale = 1,
    Future<void> Function(LoginServer server)? act,
  }) async {
    final fake = server ?? LoginServer();
    fake.install(tester);
    await shoot(
      tester,
      name,
      device,
      LoginScreen(key: UniqueKey(), onLoggedIn: () {}),
      brightness: brightness,
      textScale: scale,
      act: () async {
        await tester.pump(const Duration(seconds: 2));
        await act?.call(fake);
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
  }

  final google = find.text('使用 Google 登入');
  final passkey = find.text('使用 Passkey 登入');

  testWidgets('啟動', (tester) async {
    at(12);
    for (final (device, look) in [
      (Device.iphone, _light),
      (Device.android, _dark),
      (Device.tablet, _light),
    ]) {
      await shoot(
        tester,
        'splash',
        device,
        SplashScreen(key: UniqueKey(), onDone: () {}),
        brightness: look,
      );
    }
  });

  testWidgets('四個時段', (tester) async {
    for (final (name, hour) in [
      ('dawn', 6),
      ('day', 12),
      ('dusk', 17),
      ('night', 21),
    ]) {
      at(hour, 30);
      await shot(tester, 'login-$name', Device.iphone);
    }
  });

  testWidgets('各種尺寸', (tester) async {
    at(12);
    for (final (device, look, scale) in [
      (Device.narrow, _light, 1.0),
      (Device.narrow, _light, 2.0),
      (Device.narrow, _dark, 2.0),
      (Device.android, _dark, 1.0),
      (Device.se, _light, 1.0),
      (large, _light, 1.0),
      (Device.tablet, _light, 1.0),
      (wide, _dark, 1.0),
      (sideways, _light, 1.0),
    ]) {
      await shot(tester, 'login', device, brightness: look, scale: scale);
    }
  });

  testWidgets('登不進去？', (tester) async {
    at(12);
    for (final (device, look, scale) in [
      (Device.iphone, _light, 1.0),
      (Device.android, _dark, 1.0),
      (Device.narrow, _light, 2.0),
    ]) {
      await shot(
        tester,
        'login-help',
        device,
        brightness: look,
        scale: scale,
        act: (_) async {
          await tester.ensureVisible(find.text('登不進去？'));
          await tester.tap(find.text('登不進去？'));
        },
      );
    }
  });

  testWidgets('失敗與等待', (tester) async {
    at(12);
    await shot(
      tester,
      'login-offline',
      Device.iphone,
      server: LoginServer()..config = null,
    );
    await shot(
      tester,
      'login-no-google',
      Device.android,
      server: LoginServer(config: loginConfig(google: false)),
    );
    await shot(
      tester,
      'login-waiting',
      Device.iphone,
      act: (server) => server.press(tester, google),
    );
    await shot(
      tester,
      'login-cancelled',
      Device.android,
      brightness: _dark,
      act: (server) async {
        await server.press(tester, passkey);
        await tester.pump(const Duration(minutes: 5));
        await server.settle(tester);
      },
    );
    for (final (name, status, message, device, scale) in [
      ('disabled', 403, '帳號已停用，請聯繫管理員', Device.iphone, 1.0),
      ('not-allowed', 403, '此 Email 未被管理員允許註冊', Device.narrow, 1.0),
      ('not-allowed', 403, '此 Email 未被管理員允許註冊', Device.narrow, 2.0),
      ('expired', 400, 'state_mismatch', Device.android, 1.0),
    ]) {
      await shot(
        tester,
        'login-$name',
        device,
        scale: scale,
        act: (server) async {
          server.login = reply({'error': message}, status);
          await server.press(tester, google);
          await server.comeBack(tester, googleBack);
        },
      );
    }
    at(21);
    await shot(
      tester,
      'login-disabled-night',
      Device.iphone,
      act: (server) async {
        await server.press(tester, google);
        await server.comeBack(tester, googleBack);
      },
    );
  });
}
