// 使用教學：打開就是目錄，可以搜尋、照順序看，學過的記在這支手機裡。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/generated/guide_lessons.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/entry/guide_center.dart';
import 'package:assetpilot/screens/login_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/motion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'entry_fixture.dart';

Future<void> tapGuide(WidgetTester tester, String label) async {
  final button = find.text(label);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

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

String titleOf(String id) =>
    guideLessons.firstWhere((lesson) => lesson.id == id).title;

void main() {
  testWidgets('新的人登入後直接看到主畫面，教學不會自己蓋上來', (tester) async {
    final server = LoginServer()..install(tester);
    server.login = LoginServer.loggedIn();
    addTearDown(() => ApiClient.instance.authState.value = false);
    ApiClient.instance.authState.value = false;
    // 登入成功就換掉登入頁，和 `app.dart` 的 AuthGate 相同。
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: ValueListenableBuilder(
          valueListenable: ApiClient.instance.authState,
          builder: (context, loggedIn, _) => loggedIn
              ? const Scaffold(body: Text('主畫面'))
              : LoginScreen(onLoggedIn: () {}),
        ),
      ),
    );
    await server.settle(tester);
    await server.press(tester, find.text('使用 Google 登入'));
    await server.comeBack(tester, googleBack);
    await server.settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('主畫面'), findsOneWidget);
    expect(find.byType(GuideCenter), findsNothing);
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
            onPressed: () =>
                GuideCenter.show(context, userId: userId, isAdmin: isAdmin),
            child: const Text('打開'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打開'));
    await tester.pumpAndSettle();
  }

  /// 不管停在哪一課，回到打開教學以前。
  Future<void> leaveGuide(WidgetTester tester) async {
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .popUntil((route) => route.isFirst);
    await tester.pumpAndSettle();
    expect(find.byType(GuideCenter), findsNothing);
  }

  testWidgets('只能看的人：先說要記帳該去哪裡，能記帳的人不用說', (tester) async {
    final server = LoginServer()..install(tester);
    final api = ApiClient.instance;
    await openGuide(tester);
    expect(find.text(trKey('uiLedgersWelcomeViewer')), findsNothing);
    await leaveGuide(tester);
    await api.setActiveLedgerId('', readOnly: true);
    addTearDown(() => api.setActiveLedgerId(''));
    await openGuide(tester);
    expect(find.text(trKey('uiLedgersWelcomeViewer')), findsOneWidget);
    for (final id in ['recurring', 'invest', 'import']) {
      expect(find.text(titleOf(id)), findsOneWidget);
    }
    await searchCatalog(tester, '轉帳');
    // 打開就播，播完停下來，按鈕變成重播。
    await tapGuide(tester, titleOf('transfer'));
    expect(find.text(trKey('uiGuideReplay')), findsOneWidget);
    expect(server.requests, isEmpty);
  });

  testWidgets('搜尋教學、找不到及清空，課文可按順序往返', (tester) async {
    final server = LoginServer()..install(tester);
    final chapter = guideLessons.firstWhere((lesson) => lesson.id == 'import');
    await openGuide(tester);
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
    expect(server.requests, isEmpty);
  });

  testWidgets('教學完成進度保存在本機，重開仍在且不同帳號各自保存', (tester) async {
    final server = LoginServer()..install(tester);
    final title = titleOf('transfer');
    Future<void> openChapter(String userId) async {
      await openGuide(tester, userId: userId);
      await searchCatalog(tester, title.substring(0, 2));
      await tapGuide(tester, title);
    }

    await openChapter('reader-1');
    await tapGuide(tester, trKey('uiGuideComplete'));
    expect(find.text(trKey('uiGuideCompleted')), findsOneWidget);
    await leaveGuide(tester);
    await openChapter('reader-2');
    expect(find.text(trKey('uiGuideCompleted')), findsNothing);
    await leaveGuide(tester);
    await openChapter('reader-1');
    expect(find.text(trKey('uiGuideCompleted')), findsOneWidget);
    await tapGuide(tester, trKey('uiGuideReset'));
    expect(find.text(trKey('uiGuideCompleted')), findsNothing);
    await leaveGuide(tester);
    await openChapter('reader-1');
    expect(find.text(trKey('uiGuideComplete')), findsOneWidget);
    expect(server.requests, isEmpty);
  });

  testWidgets('教學目錄只對管理員顯示管理課程', (tester) async {
    final server = LoginServer()..install(tester);
    final title = guideLessons.firstWhere((lesson) => lesson.admin).title;
    await openGuide(tester);
    await searchCatalog(tester, title.substring(0, 4));
    expect(find.text(title), findsNothing);
    await leaveGuide(tester);
    await openGuide(tester, isAdmin: true);
    expectProgress(0, admin: true);
    await searchCatalog(tester, title.substring(0, 4));
    expect(find.text(title), findsOneWidget);
    expect(server.requests, isEmpty);
  });
}
