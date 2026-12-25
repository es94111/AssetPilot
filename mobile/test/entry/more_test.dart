// 「更多」：全部功能、切換帳本、隱藏金額、登出。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/screens/budgets_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../add/add_harness.dart' show setUpAdd;
import 'drafts_fixture.dart';
import 'more_fixture.dart';

void main() {
  setUpAdd();

  Future<void> open(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(390, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildAssetPilotTheme(Brightness.light), home: page),
    );
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pumpAndSettle();
  }

  testWidgets('分組與順序和網頁的「更多」相同', (tester) async {
    await signIn(tester);
    await open(tester, morePage());
    final headings = [
      '切換帳本',
      '隱藏金額',
      '記帳',
      '投資',
      '規劃',
      '分析',
      '設定',
      '在網頁版使用',
      '關於',
      '登出',
    ].map((text) => tester.getTopLeft(find.text(text)).dy).toList();
    expect(headings, [...headings]..sort());
    for (final text in [
      ...['首頁', '明細', '行事曆', '帳戶'],
      ...['持股', '交易', '股利', '損益', '定期定額'],
      ...['預算', '目標與貸款', '固定收支', '報表'],
      ...['帳號與偏好', '分類'],
      ...['發票', '對帳', '績效', '年度月表', '熱力圖', '標籤', 'AI 工具'],
      ...['API 與 Webhook', '匯入匯出'],
      ...['使用教學', '版本資訊', '資料來源與授權', '隱私權政策', '服務條款'],
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets('導覽列上有的頁面直接切過去，沒有的在這裡打開', (tester) async {
    await signIn(tester);
    final went = <String>[];
    await open(
      tester,
      morePage(went: went, pinned: ['home', 'stocks', 'accounts']),
    );
    for (final text in ['首頁', '明細', '持股', '帳戶']) {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }
    expect(went, ['home', 'transactions', 'stocks', 'accounts']);
    await tester.tap(find.byTooltip('編輯常用導覽'));
    expect(went.last, 'edit');

    await tester.tap(find.text('預算'));
    await tester.pumpAndSettle();
    expect(find.byType(BudgetsScreen), findsOneWidget);
    expect(went, hasLength(5));
  });

  testWidgets('用別的說法也找得到', (tester) async {
    await signIn(tester);
    await open(tester, morePage());
    for (final (word, found) in [
      ('股利', '股利'),
      ('股票', '持股'),
      ('幣別', '帳號與偏好'),
      ('登出', '登出'),
      ('隱藏', '隱藏金額'),
      ('共用', '切換帳本'),
    ]) {
      await search(tester, word);
      expect(find.text(found), findsWidgets, reason: word);
      expect(find.text('預算'), findsNothing, reason: word);
    }
    await search(tester, 'zzz');
    expect(find.text('找不到符合的功能，換個關鍵字試試。'), findsOneWidget);
  });

  testWidgets('關於與網頁功能打開正確的網址，打不開會說', (tester) async {
    await signIn(tester);
    var opened = catchLinks(tester);
    await open(tester, morePage());
    for (final (text, path) in [
      ('績效', '/stocks/performance'),
      ('年度月表', '/finance/info-board'),
      ('熱力圖', '/finance/reports?tab=heatmap'),
      ('標籤', '/finance/tags'),
      ('AI 工具', '/settings/mcp'),
      ('API 與 Webhook', '/settings/api-integration'),
      ('匯入匯出', '/settings/export'),
      ('資料來源與授權', '/api-credits'),
      ('隱私權政策', '/privacy'),
      ('服務條款', '/terms'),
    ]) {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
      expect(opened.last, '${ApiClient.instance.baseUrl}$path');
    }
    opened = catchLinks(tester, opens: false);
    await tester.tap(find.text('標籤'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(trKey('mobileLegacyUnableToOpenBrowser')), findsOneWidget);
  });

  testWidgets('寫出目前的帳本，檢視者看得到只能查看', (tester) async {
    await signIn(tester);
    await open(tester, morePage());
    expect(find.text('個人帳本'), findsOneWidget);

    await signIn(tester, ledgerId: 'home', readOnly: true);
    await open(tester, KeyedSubtree(key: UniqueKey(), child: morePage()));
    expect(find.text('我們家，只能查看'), findsOneWidget);

    await signIn(tester, ledgerId: 'home', readOnly: true, online: false);
    await open(tester, KeyedSubtree(key: UniqueKey(), child: morePage()));
    await waitForRetries(tester);
    expect(find.text('共用帳本，只能查看'), findsOneWidget);
  });

  testWidgets('隱藏金額的開關馬上生效', (tester) async {
    await signIn(tester);
    addTearDown(() => setAmountsHidden(false));
    await open(tester, morePage());
    await tester.tap(find.text('隱藏金額'));
    await tester.pumpAndSettle();
    expect(amountsHidden.value, isTrue);
    expect(tester.widget<ApSwitch>(find.byType(ApSwitch)).value, isTrue);
  });

  testWidgets('登出先問一次，取消就留在原地', (tester) async {
    final calls = await signIn(tester);
    var out = 0;
    await open(tester, morePage(onLoggedOut: () => out++));
    await tester.tap(find.text('登出'));
    await tester.pumpAndSettle();
    expect(find.text('要登出嗎？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(out, 0);
    expect(ApiClient.instance.isLoggedIn, isTrue);

    await tester.tap(find.text('登出'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('登出').last);
    await tester.pumpAndSettle();
    expect(out, 1);
    expect(calls, contains('POST /api/auth/logout'));
    expect(ApiClient.instance.isLoggedIn, isFalse);
  });

  testWidgets('還有沒送出的草稿時，登出前說清楚有幾筆', (tester) async {
    await signIn(tester);
    await putDrafts([draftOf(1), draftOf(2)]);
    await open(tester, morePage());
    await tester.tap(find.text('登出'));
    await tester.pumpAndSettle();
    expect(find.text('仍有未送出的草稿'), findsOneWidget);
    expect(find.textContaining('2 筆草稿尚未入帳'), findsOneWidget);
    expect(await OfflineDraftService.instance.list(), hasLength(2));
  });
}
