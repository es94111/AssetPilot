// 使用教學：最多三張、隨時可以跳過、每一張都能直接記一筆；新的人登入後自動打開一次。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/generated/guide_lessons.dart';
import 'package:assetpilot/screens/entry/first_run.dart';
import 'package:assetpilot/screens/entry/start_cards.dart';
import 'package:assetpilot/screens/login_screen.dart';
import 'package:assetpilot/screens/onboarding_screen.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/motion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../invites/invite_answers.dart' show inviteRow;
import '../ui/tx_fixture.dart' show reply;
import 'entry_fixture.dart';

Future<void> tapGuide(WidgetTester tester, String label) async {
  final button = find.text(label);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> openCatalog(WidgetTester tester) =>
    tapGuide(tester, trKey('uiGuideMore'));

Future<void> searchCatalog(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pumpAndSettle();
}

void expectProgress(int learned, {bool admin = false}) {
  final total = guideLessons.where((lesson) => admin || !lesson.admin).length;
  expect(
    find.bySemanticsLabel('${trKey('uiGuideProgress')} $learned / $total'),
    findsOneWidget,
  );
}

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

  testWidgets('有帳本邀請在等：不蓋上教學，也不記成看過，回覆以後下次登入再說', (tester) async {
    final server = LoginServer();
    const path = '/api/ledgers/invitations';
    for (final waiting in [
      {
        'invitations': [inviteRow()],
        'unverified': 0,
        'joined': <Object>[],
      },
      {'invitations': <Object>[], 'unverified': 1, 'joined': <Object>[]},
    ]) {
      server.others[path] = (_) => reply(waiting);
      await logIn(tester, server);
      expect(find.text('主畫面'), findsOneWidget);
      expect(find.byType(OnboardingScreen), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
    server.others[path] = (_) => reply({
      'invitations': <Object>[],
      'unverified': 0,
      'joined': <Object>[],
    });
    await logIn(tester, server, keepPlugins: true);
    expect(find.byType(OnboardingScreen), findsOneWidget);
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

  Future<void> openGuide(
    WidgetTester tester, {
    String userId = '',
    bool isAdmin = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        builder: (_, child) => ApMotionScope(child: child!),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => OnboardingScreen.show(
              context,
              userId: userId,
              isAdmin: isAdmin,
            ),
            child: const Text('打開'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打開'));
    await tester.pumpAndSettle();
  }

  testWidgets('三個步驟可以往返，最後關閉教學', (tester) async {
    final server = LoginServer()..install(tester);
    await openGuide(tester);
    expect(find.text('記一筆'), findsOneWidget);
    expect(find.text('記第一筆'), findsNothing);
    expect(find.bySemanticsLabel('第 1 步，共 3 步'), findsOneWidget);
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(find.text(trKey('uiAppStartHomeTitle')), findsOneWidget);
    await tester.tap(find.text(trKey('uiGuidePrevious')));
    await tester.pumpAndSettle();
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

  testWidgets('試記午餐可重播，也能在播放中直接下一步', (tester) async {
    final server = LoginServer()..install(tester);
    await openGuide(tester);
    final practice = find.text(trKey('uiGuidePractice'));
    final replay = find.text(trKey('uiGuideReplay'));
    await tester.tap(practice);
    await tester.pumpAndSettle();
    expect(replay, findsOneWidget);
    expect(find.bySemanticsLabel(trKey('uiGuideDone')), findsOneWidget);
    await tester.tap(replay);
    await tester.pump();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('第 2 步，共 3 步'), findsOneWidget);
    await tester.tap(find.text(trKey('uiGuidePrevious')));
    await tester.pumpAndSettle();
    expect(replay, findsOneWidget);
    expect(server.requests, isEmpty);
  });

  for (final (name, features) in [
    ('Android', const FakeAccessibilityFeatures(disableAnimations: true)),
    ('iOS', const FakeAccessibilityFeatures(reduceMotion: true)),
  ]) {
    testWidgets('$name 減少動態時立即顯示結果，按鈕仍可操作', (tester) async {
      final server = LoginServer()..install(tester);
      tester.platformDispatcher.accessibilityFeaturesTestValue = features;
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await openGuide(tester);
      await tester.tap(find.text(trKey('uiGuidePractice')));
      await tester.pump();
      expect(find.bySemanticsLabel(trKey('uiGuideDone')), findsOneWidget);
      expect(find.text(trKey('uiGuideReplay')), findsNothing);
      await tester.tap(find.text('下一步'));
      await tester.pump();
      expect(find.bySemanticsLabel('第 2 步，共 3 步'), findsOneWidget);
      expect(find.text(trKey('uiGuidePlay')), findsNothing);
      expect(server.requests, isEmpty);
    });
  }

  testWidgets('只能看的人：教學直接是目錄，不教他記帳，也不會自動打開', (tester) async {
    final server = LoginServer()..install(tester);
    final api = ApiClient.instance;
    await api.setActiveLedgerId('', readOnly: true);
    try {
      await openGuide(tester);
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.text(trKey('uiAppStartAddTitle')), findsNothing);
      expect(find.text(trKey('uiLedgersWelcomeViewer')), findsOneWidget);
      // 前面沒有入門三步，不能說「回到入門教學」。
      expect(find.text(trKey('uiGuideBack')), findsNothing);
      String titleOf(String id) =>
          guideLessons.firstWhere((lesson) => lesson.id == id).title;
      for (final id in ['recurring', 'invest', 'import']) {
        expect(find.text(titleOf(id)), findsOneWidget);
      }
      await searchCatalog(tester, '轉帳');
      // 打開就播，播完停下來，按鈕變成重播。
      await tapGuide(tester, titleOf('transfer'));
      expect(find.text(trKey('uiGuideReplay')), findsOneWidget);
      expect(find.text(trKey('uiGuideBack')), findsNothing);
      expect(server.requests, isEmpty);

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.popUntil((route) => route.isFirst);
      await tester.pumpAndSettle();
      Future<void> logInAgain() async {
        unawaited(offerFirstRun(navigator));
        await server.settle(tester);
        await tester.pumpAndSettle();
      }

      await logInAgain();
      expect(find.byType(OnboardingScreen), findsNothing);
      await api.setActiveLedgerId('');
      await logInAgain();
      expect(find.byType(OnboardingScreen), findsOneWidget);
    } finally {
      await api.setActiveLedgerId('');
    }
  });

  testWidgets('搜尋教學、找不到及清空，課文可按順序往返', (tester) async {
    final server = LoginServer()..install(tester);
    final chapter = guideLessons.firstWhere((lesson) => lesson.id == 'import');
    await openGuide(tester);
    await openCatalog(tester);
    expectProgress(0);
    await searchCatalog(tester, '不存在的測試關鍵字');
    expect(find.text(trKey('uiGuideEmpty')), findsOneWidget);
    await tester.tap(find.byTooltip(trKey('uiGuideClearSearch')));
    await tester.pumpAndSettle();
    await searchCatalog(tester, chapter.title.substring(0, 2));
    await tapGuide(tester, chapter.title);
    expect(find.text(chapter.app), findsOneWidget);
    expect(find.text(chapter.web), findsOneWidget);
    for (final step in chapter.steps) {
      expect(find.text(step), findsOneWidget);
    }
    expect(find.text(chapter.result), findsOneWidget);
    final following = guideLessons[guideLessons.indexOf(chapter) + 1];
    await tapGuide(tester, trKey('uiGuideNextLesson'));
    expect(find.text(following.title), findsOneWidget);
    await tapGuide(tester, trKey('uiGuidePrevLesson'));
    expect(find.text(chapter.title), findsOneWidget);
    await tapGuide(tester, trKey('uiGuideBack'));
    expect(find.text(trKey('uiAppStartAddTitle')), findsOneWidget);
    expect(server.requests, isEmpty);
  });

  testWidgets('教學完成進度保存在本機，重開仍在且不同帳號各自保存', (tester) async {
    final server = LoginServer()..install(tester);
    final chapter = guideLessons.firstWhere(
      (lesson) => lesson.id == 'transfer',
    );
    Future<void> openChapter(String userId) async {
      await openGuide(tester, userId: userId);
      await openCatalog(tester);
      await searchCatalog(tester, chapter.title.substring(0, 2));
      await tapGuide(tester, chapter.title);
    }

    Future<void> leaveGuide() async {
      await tapGuide(tester, trKey('uiGuideBack'));
      await tapGuide(tester, trKey('mobileLegacySkip'));
    }

    await openChapter('reader-1');
    await tapGuide(tester, trKey('uiGuideComplete'));
    expect(find.text(trKey('uiGuideCompleted')), findsOneWidget);
    await leaveGuide();
    await openChapter('reader-2');
    expect(find.text(trKey('uiGuideCompleted')), findsNothing);
    await leaveGuide();
    await openChapter('reader-1');
    expect(find.text(trKey('uiGuideCompleted')), findsOneWidget);
    await tapGuide(tester, trKey('uiGuideReset'));
    expect(find.text(trKey('uiGuideCompleted')), findsNothing);
    await leaveGuide();
    await openChapter('reader-1');
    expect(find.text(trKey('uiGuideComplete')), findsOneWidget);
    expect(server.requests, isEmpty);
  });

  testWidgets('教學目錄只對管理員顯示管理課程', (tester) async {
    final server = LoginServer()..install(tester);
    final adminLesson = guideLessons.firstWhere((lesson) => lesson.admin);
    await openGuide(tester);
    await openCatalog(tester);
    await searchCatalog(tester, adminLesson.title.substring(0, 4));
    expect(find.text(adminLesson.title), findsNothing);
    await tapGuide(tester, trKey('uiGuideBack'));
    await tapGuide(tester, trKey('mobileLegacySkip'));
    await openGuide(tester, isAdmin: true);
    await openCatalog(tester);
    expectProgress(0, admin: true);
    await searchCatalog(tester, adminLesson.title.substring(0, 4));
    expect(find.text(adminLesson.title), findsOneWidget);
    expect(server.requests, isEmpty);
  });
}
