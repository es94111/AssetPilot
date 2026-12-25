// 首頁、交易、記一筆的無障礙檢查：每顆按鈕都要能用報讀軟體按、有名稱、夠大。
import 'dart:ui' show Tristate;

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../add/add_harness.dart' show FakeServer, fixtureTxn, press, setUpAdd;
import '../home/fixture.dart' show FakeHomeServer;
import 'shots.dart';
import 'tx_fixture.dart' show TxServer;

/// 標示為按鈕、沒有停用，卻沒有「按下」動作的元件名稱。
List<String> deadButtons(WidgetTester tester) => _collect(tester, (data) {
  final flags = data.flagsCollection;
  return flags.isButton &&
          flags.isEnabled != Tristate.isFalse &&
          !data.hasAction(SemanticsAction.tap)
      ? data.label.isEmpty
            ? data.tooltip
            : data.label
      : null;
});

/// 可以按卻沒有名稱的元件位置。
List<String> namelessButtons(WidgetTester tester) => _collect(
  tester,
  (data) =>
      data.hasAction(SemanticsAction.tap) &&
          data.label.isEmpty &&
          data.tooltip.isEmpty &&
          data.value.isEmpty &&
          data.hint.isEmpty
      ? '${data.rect}'
      : null,
);

List<String> _collect(
  WidgetTester tester,
  String? Function(SemanticsData data) check,
) {
  final found = <String>[];
  void visit(SemanticsNode node) {
    if (!node.isInvisible && !node.isMergedIntoParent) {
      if (check(node.getSemanticsData()) case final name?) {
        found.add(name.replaceAll('\n', ' '));
      }
    }
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return found;
}

void main() {
  setUpAdd();

  Future<void> look(
    WidgetTester tester,
    String name,
    Widget page, [
    Future<void> Function()? act,
  ]) async {
    final handle = tester.ensureSemantics();
    await shoot(
      tester,
      name,
      Device.android,
      page,
      act: () async {
        await tester.pump(const Duration(seconds: 3));
        await tester.pump(const Duration(seconds: 1));
        await act?.call();
        await tester.pump(const Duration(seconds: 1));
        expect(deadButtons(tester), isEmpty, reason: '報讀軟體按不到');
        expect(namelessButtons(tester), isEmpty, reason: '沒有名稱');
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      },
    );
    handle.dispose();
  }

  testWidgets('首頁', (tester) async {
    FakeHomeServer().install();
    await look(
      tester,
      'home',
      DashboardScreen(preferenceUserId: 'demo', onLedgerChanged: () {}),
    );
  });

  testWidgets('交易', (tester) async {
    await TxServer().install();
    await look(tester, 'tx', const TransactionsScreen());
  });

  testWidgets('記一筆', (tester) async {
    ApiClient.testClientFactory = FakeServer().client;
    await look(
      tester,
      'add',
      const TransactionFormScreen(),
      () => press(tester, '120'),
    );
  });

  testWidgets('記一筆：外幣、轉帳與編輯', (tester) async {
    ApiClient.testClientFactory = FakeServer().client;
    await look(
      tester,
      'add-foreign',
      const TransactionFormScreen(initialAccount: '日幣帳戶'),
      () => press(tester, '1200'),
    );
    await look(
      tester,
      'add-transfer',
      const TransactionFormScreen(initialType: 'transfer'),
      () => press(tester, '500'),
    );
    await look(
      tester,
      'add-edit',
      TransactionFormScreen(existing: fixtureTxn()),
    );
  });
}
