// 隱私權政策、服務條款、資料來源與授權：每一個字都在，連結、信箱、目錄都能按，沒登入和離線也看得到。
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/generated/legal_texts.dart';
import 'package:assetpilot/screens/about/credits_screen.dart';
import 'package:assetpilot/screens/about/legal_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/steps.dart' show catchLinks, has, openPage, press, settle;

void main() {
  /// 信箱是分開的一段，要找整段文字。
  Finder paragraph(String text) =>
      find.byWidgetPredicate((w) => w is Text && _words(w) == text);

  for (final (name, document, text) in [
    ('隱私權政策', LegalDocument.privacy, legalPrivacy),
    ('服務條款', LegalDocument.terms, legalTerms),
  ]) {
    testWidgets('$name：每一段都在', (tester) async {
      await openPage(
        tester,
        LegalScreen(document),
        size: const Size(400, 30000),
      );
      expect(find.text(name), findsOneWidget);
      for (final words in [
        text.subtitle,
        text.updated,
        for (final (index, section) in text.sections.indexed) ...[
          '${index + 1}. ${section.title}',
          for (final block in section.blocks) ...[
            if (block.text.isNotEmpty) block.text,
            ...block.items,
          ],
        ],
      ]) {
        expect(paragraph(words), findsWidgets, reason: words);
      }
    });
  }

  testWidgets('目錄跳到那一節，寬的畫面放在左邊', (tester) async {
    await openPage(
      tester,
      const LegalScreen(LegalDocument.privacy),
      size: const Size(400, 800),
    );
    expect(find.text('11. 聯絡我們'), findsOneWidget);
    final last = find.text('11. 聯絡我們');
    expect(tester.getTopLeft(last).dy, greaterThan(800));
    await press(tester, '目錄');
    await press(tester, find.text('11. 聯絡我們').first);
    expect(tester.getTopLeft(find.text('11. 聯絡我們').last).dy, lessThan(800));

    await openPage(
      tester,
      const LegalScreen(LegalDocument.privacy),
      size: const Size(1112, 800),
    );
    await press(tester, find.text('5. 資料分享').first);
    expect(tester.getTopLeft(find.text('5. 資料分享').last).dy, lessThan(200));
  });

  testWidgets('信箱可以寫信；沒有寄信的 App 時複製', (tester) async {
    final opened = catchLinks(tester);
    await openPage(
      tester,
      const LegalScreen(LegalDocument.privacy),
      size: const Size(400, 30000),
    );
    Future<void> tapMail() async {
      await tester.tapOnText(
        find.textRange.ofSubstring('assetpilot@shao.one').last,
      );
      await settle(tester);
    }

    await tapMail();
    expect(opened, ['mailto:assetpilot@shao.one']);

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    catchLinks(tester, opens: false);
    await tapMail();
    expect(copied, 'assetpilot@shao.one');
    expect(has('已經複製 assetpilot@shao.one'), findsOneWidget);
  });

  testWidgets('文字可以選取，最下面可以換到另外兩頁', (tester) async {
    await openPage(
      tester,
      const LegalScreen(LegalDocument.terms),
      size: const Size(400, 5000),
    );
    expect(find.byType(SelectionArea), findsOneWidget);
    await press(tester, 'API 使用與授權');
    expect(find.byType(CreditsScreen), findsOneWidget);
    await press(tester, '隱私權政策');
    expect(find.text(legalPrivacy.subtitle), findsOneWidget);
  });

  testWidgets('隱私政策可以開啟網頁刪除帳號的說明', (tester) async {
    final opened = catchLinks(tester);
    await openPage(
      tester,
      const LegalScreen(LegalDocument.privacy),
      size: const Size(400, 30000),
    );
    await press(tester, '刪除帳號與資料');
    expect(opened.single, endsWith('/account-deletion'));
  });

  testWidgets('外部服務和 lib/external-apis.json 相同，每一個都打得開', (tester) async {
    final opened = catchLinks(tester);
    await openPage(tester, const CreditsScreen(), size: const Size(400, 9000));
    final total = outsideServices.length;
    expect(has('共 $total 項：資料查詢'), findsOneWidget);
    for (final api in outsideServices) {
      expect(find.text(api.name), findsWidgets);
      expect(find.text(api.description), findsOneWidget);
      if (api.attribution case final source?) {
        expect(find.text(source), findsOneWidget);
      }
      final link = find.bySemanticsLabel('${api.name} 的官方網站（打開瀏覽器）');
      await tester.tap(link);
      await tester.pump();
      expect(opened.last, startsWith(api.url));
    }
    // 測試機只有 mobile/ 與 shared/ 時沒有正本，由 npm run check:i18n 比對。
    final source = File('../lib/external-apis.json');
    if (source.existsSync()) {
      expect(jsonDecode(source.readAsStringSync()), hasLength(total));
    }
  });
}

String _words(Text widget) =>
    widget.data ?? widget.textSpan!.toPlainText(includeSemanticsLabels: false);
