// 帳戶頁測試共用的步驟：打開畫面、按、等、讀出畫面上的字。
import 'dart:convert';

import 'package:assetpilot/ledger_changes.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'fixture.dart';

/// 打開 [page] 並等資料讀完。
Future<void> show(
  WidgetTester tester,
  AccountServer server,
  Widget page, {
  bool readOnly = false,
  Size size = const Size(400, 850),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await server.install(readOnly: readOnly);
  await tester.pumpWidget(
    MaterialApp(theme: buildAssetPilotTheme(Brightness.light), home: page),
  );
  await tester.pumpAndSettle();
}

/// 帳上有東西變了，例如在別的畫面記了一筆。
void ledgerChanged() => ledgerChanges.value++;

Json bodyOf(http.Request request) => jsonDecode(request.body) as Json;

/// 讀取失敗會自己等一下再試一次，所以多等幾秒。
Future<void> wait(WidgetTester tester, [int seconds = 6]) async {
  for (var i = 0; i < seconds; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
  await tester.pumpAndSettle();
}

/// [part] 裡面看得到的字，照畫面的順序。
List<String> wordsIn(WidgetTester tester, Finder part) => [
  for (final text in tester.widgetList<RichText>(
    find.descendant(of: part, matching: find.byType(RichText)),
  ))
    // 圖示也是文字，不算。
    if (text.text.toPlainText() case final words
        when !words.runes.every((c) => c >= 0xE000 && c <= 0xF8FF))
      words,
];

/// 捲到看得到、按得到再按。
Future<void> press(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}
