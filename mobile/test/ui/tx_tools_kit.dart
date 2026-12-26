// 交易清單的排序、標籤條件與匯出，兩份測試共用的動作。
import 'dart:convert';

import 'package:assetpilot/platform/file_exchange.dart';
import 'package:assetpilot/screens/transactions/tx_header.dart';
import 'package:assetpilot/screens/transactions/tx_row.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'tx_fixture.dart';

late FakeFileExchange exchange;

Finder chip(String text) => find.widgetWithText(ApChip, text);
Finder button(String text) => find.widgetWithText(TextButton, text);

/// 畫面上由上到下的交易。
List<String> shown(WidgetTester tester) => [
  for (final row in tester.widgetList<TxRow>(find.byType(TxRow))) row.tx.id,
];

Future<void> show(
  WidgetTester tester,
  TxServer server, {
  bool readOnly = false,
  Size size = const Size(400, 2000),
  double textScale = 1,
  Widget page = const TransactionsScreen(),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await server.install(readOnly: readOnly);
  await tester.pumpWidget(MaterialApp(home: page));
  await tester.pumpAndSettle();
}

/// 寫檔案要用真的時間。做到 [done] 為止，沒有給時做幾輪就好。
Future<void> work(WidgetTester tester, [bool Function()? done]) async {
  for (var i = 0; i < (done == null ? 12 : 400); i++) {
    if (done != null && done()) break;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  if (done == null) return;
  // 面板收起來、提示出現。
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
}

bool saved() => exchange.saved.isNotEmpty;
Future<void> export(WidgetTester tester) async {
  await tester.tap(button('匯出'));
  await work(tester, saved);
}

bool Function() sees(String text) =>
    () => find.text(text).evaluate().isNotEmpty;

Future<void> openMore(WidgetTester tester) async {
  final more = find.descendant(
    of: find.byType(TxFilterBar),
    matching: find.textContaining('更多'),
  );
  await tester.ensureVisible(more);
  await tester.pumpAndSettle();
  await tester.tap(more);
  await tester.pumpAndSettle();
}

Future<void> press(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> sortBy(WidgetTester tester, String name) async {
  await openMore(tester);
  await press(tester, find.byType(ApSelect<String>));
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
  await press(tester, find.text('套用'));
}

Future<void> remove(WidgetTester tester, String label) =>
    press(tester, find.byTooltip('移除「$label」'));

/// 匯出時讀清單的要求：清單自己會合併轉帳，匯出不會。
List<Map<String, String>> exportReads(TxServer server) => [
  for (final request in server.to('GET', '/api/transactions'))
    if (request.url.queryParameters['mergeTransfers'] != '1')
      request.url.queryParameters,
];

String get savedText => utf8.decode(exchange.saved.single.bytes);
List<String> get savedNotes => [
  for (final line in const LineSplitter().convert(savedText).skip(1))
    line.split(',')[13],
];

List<Json> many(int count) => [
  for (var i = 0; i < count; i++)
    tx(
      'row$i',
      '2026-12-${(24 - i % 24).toString().padLeft(2, '0')}',
      100 + i,
      'lunch',
      'card',
      '第$i筆',
    ),
];
