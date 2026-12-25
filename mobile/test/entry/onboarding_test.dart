// 使用教學：最多三張、隨時可以跳過、每一張都能直接記一筆；新的人登入後自動打開一次。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/entry/start_cards.dart';
import 'package:assetpilot/screens/login_screen.dart';
import 'package:assetpilot/screens/onboarding_screen.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'entry_fixture.dart';

void main() {
  /// 和 `app.dart` 的 AuthGate 相同：登入成功就換掉登入頁。
  Widget gate() => MaterialApp(
    theme: buildAssetPilotTheme(Brightness.light),
    home: ValueListenableBuilder(
      valueListenable: ApiClient.instance.authState,
      builder: (context, loggedIn, _) => loggedIn
          ? const Scaffold(body: Text('主畫面'))
          : LoginScreen(onLoggedIn: () {}),
    ),
  );

  Future<void> logIn(
    WidgetTester tester,
    LoginServer server, {
    bool keepPlugins = false,
  }) async {
    if (!keepPlugins) server.install(tester);
    server.login = LoginServer.loggedIn();
    ApiClient.instance.authState.value = false;
    await tester.pumpWidget(gate());
    await server.settle(tester);
    await server.press(tester, find.text('使用 Google 登入'));
    await server.comeBack(tester, googleBack);
    await server.settle(tester);
    await tester.pump(const Duration(seconds: 1));
  }

  tearDown(() => ApiClient.instance.authState.value = false);

  test('最多三張', () => expect(startCards(), hasLength(lessThanOrEqualTo(3))));

  testWidgets('帳本是空的：登入後打開教學，跳過以後不再自動打開', (tester) async {
    final server = LoginServer();
    await logIn(tester, server);
    expect(find.text('記第一筆'), findsOneWidget);
    await tester.tap(find.text('跳過'));
    await tester.pumpAndSettle();
    expect(find.text('主畫面'), findsOneWidget);
    expect(find.byType(OnboardingScreen), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await logIn(tester, server, keepPlugins: true);
    expect(find.text('主畫面'), findsOneWidget);
    expect(find.byType(OnboardingScreen), findsNothing);
  });

  testWidgets('已經有帳的人登入後直接看到主畫面', (tester) async {
    await logIn(tester, LoginServer()..transactions = 12);
    expect(find.text('主畫面'), findsOneWidget);
    expect(find.byType(OnboardingScreen), findsNothing);
  });

  testWidgets('第一張就能記第一筆，不用看完', (tester) async {
    await logIn(tester, LoginServer());
    await tester.tap(find.text('記第一筆'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TransactionFormScreen), findsOneWidget);
    await tester.tap(find.byTooltip('關閉'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('主畫面'), findsOneWidget);
    expect(find.byType(OnboardingScreen), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('一張一張看，最後一張可以先看看；唯讀帳本不放記一筆', (tester) async {
    final server = LoginServer()..install(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => OnboardingScreen.show(context),
            child: const Text('打開'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打開'));
    await tester.pumpAndSettle();
    expect(find.text('記一筆'), findsOneWidget);
    expect(find.text('記第一筆'), findsNothing);
    expect(find.bySemanticsLabel('第 1 步，共 3 步'), findsOneWidget);
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('第 3 步，共 3 步'), findsOneWidget);
    expect(find.textContaining('「使用教學」'), findsOneWidget);
    await tester.tap(find.text('先看看'));
    await tester.pumpAndSettle();
    expect(find.text('打開'), findsOneWidget);
    expect(server.requests, isEmpty);
  });
}
