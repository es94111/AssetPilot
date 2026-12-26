import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/calendar/calendar_screen.dart';
import 'package:assetpilot/screens/invoices/invoices_screen.dart';
import 'package:assetpilot/screens/more_screen.dart';
import 'package:assetpilot/screens/plan/plan_screen.dart';
import 'package:assetpilot/screens/reconciliation/reconciliation_screen.dart';
import 'package:assetpilot/screens/transaction_detail_screen.dart';
import 'package:assetpilot/screens/transactions/tx_receipt.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response response(Object? data, [int status = 200]) => http.Response(
  jsonEncode(data),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  testWidgets('明細裡的發票可重試，解除綁定後重新讀取交易', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    SharedPreferences.setMockInitialValues({});
    await ApiClient.instance.setActiveLedgerId('personal:fixture');
    var details = 0;
    var released = false;
    var refreshes = 0;
    final summary = {
      'id': 'receipt',
      'invoiceNumber': 'AB00150120',
      'sellerName': '',
    };
    final tx = {
      'id': 'tx',
      'type': 'expense',
      'date': '2026-11-13',
      'amount': 120,
      'note': '發票交易',
    };
    ApiClient.testClientFactory = () => MockClient((request) async {
      switch (request.url.path) {
        case '/api/transactions':
          expect(request.url.queryParameters['includeLinkedInvoice'], '1');
          if (released) {
            refreshes += 1;
            if (refreshes == 1) return response({'error': 'fixture'}, 500);
          }
          return response({
            'data': [
              {...tx, 'linkedInvoice': released ? null : summary},
            ],
          });
        case '/api/transactions/tx':
          return response(tx);
        case '/api/categories':
        case '/api/accounts':
          return response([]);
        case '/api/invoices/receipt':
          expect(request.headers[ApiClient.ledgerHeader], 'personal:fixture');
          details += 1;
          if (details == 1) return response({'error': 'fixture'}, 500);
          return response({
            ...summary,
            'transactionId': released ? null : 'tx',
            'issueDate': '2026-11-13',
            'invoiceTotal': 150,
            'paidAmount': 120,
            'voucherAmount': 30,
            'items': [],
          });
        default:
          throw StateError('Unexpected path ${request.url.path}');
      }
    });
    addTearDown(() async {
      ApiClient.testClientFactory = null;
      await ApiClient.instance.clearActiveLedger();
    });

    Future<void> show() async {
      await tester.pumpWidget(
        MaterialApp(
          home: TransactionDetailScreen(
            key: UniqueKey(),
            transaction: Txn.fromJson({...tx, 'linkedInvoice': summary}),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final receipt = find.byType(TxReceipt);
    Finder inReceipt(String text) =>
        find.descendant(of: receipt, matching: find.textContaining(text));

    await show();
    expect(inReceipt('AB-00150120'), findsOneWidget);
    expect(inReceipt(trKey('featuresInvoicesUnknownSeller')), findsOneWidget);
    expect(
      inReceipt(trKey('featuresInvoicesDetailUnavailable')),
      findsOneWidget,
    );
    await tester.tap(inReceipt(trKey('uiAppRetry')));
    await tester.pumpAndSettle();
    expect(details, 2);
    for (final amount in ['150', '120', '30']) {
      expect(inReceipt(amount), findsWidgets);
    }
    expect(inReceipt(trKey('featuresInvoicesNoItems')), findsOneWidget);

    released = true;
    await show();
    expect(inReceipt(trKey('featuresInvoicesBindingChanged')), findsOneWidget);
    expect(
      inReceipt(trKey('featuresInvoicesTransactionsRefreshFailed')),
      findsOneWidget,
    );
    await tester.tap(inReceipt(trKey('uiAppRetry')));
    await tester.pumpAndSettle();
    expect(refreshes, 2);
    expect(receipt, findsNothing);
    expect(find.text('發票交易'), findsOneWidget);
  });

  testWidgets('交易發票明細可單獨調整品項分類，失敗時還原', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    SharedPreferences.setMockInitialValues({});
    await ApiClient.instance.setActiveLedgerId('personal:fixture');
    var changed = 0;
    var patches = 0;
    final summary = {
      'id': 'receipt',
      'invoiceNumber': 'AB00150120',
      'sellerName': '發票驗收商店',
    };
    final tx = {
      'id': 'tx',
      'type': 'expense',
      'date': '2026-11-13',
      'amount': 120,
      'note': '發票交易',
    };
    Map<String, dynamic> detail(
      String? cookieCategory,
      String? drinkCategory,
    ) => {
      ...summary,
      'transactionId': 'tx',
      'issueDate': '2026-11-13',
      'invoiceTotal': 150,
      'paidAmount': 120,
      'voucherAmount': 30,
      'allocationStatus': 'ready',
      'items': [
        {
          'id': 'item-cookie',
          'name': '餅乾',
          'quantity': '2',
          'unitPrice': 50,
          'subtotal': 100,
          'categoryId': cookieCategory,
          'netAmount': 90,
        },
        {
          'id': 'item-drink',
          'name': '飲料',
          'quantity': '1',
          'unitPrice': 50,
          'subtotal': 50,
          'categoryId': drinkCategory,
          'netAmount': 30,
        },
      ],
    };
    ApiClient.testClientFactory = () => MockClient((request) async {
      switch (request.url.path) {
        case '/api/transactions/tx':
          return response(tx);
        case '/api/categories':
          return response([
            {
              'id': 'food',
              'name': '餐飲',
              'type': 'expense',
              'color': '#ef4444',
              'parentId': '',
              'isDefault': false,
            },
            {
              'id': 'household',
              'name': '家用品',
              'type': 'expense',
              'color': '#3b82f6',
              'parentId': '',
              'isDefault': false,
            },
          ]);
        case '/api/accounts':
          return response([]);
        case '/api/invoices/receipt':
          if (request.method == 'GET') return response(detail('food', null));
          patches += 1;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          if (patches == 1) {
            expect(body, {
              'itemCategories': [
                {'id': 'item-drink', 'categoryId': 'household'},
              ],
            });
            return response(detail('food', 'household'));
          }
          expect(body, {
            'itemCategories': [
              {'id': 'item-cookie', 'categoryId': 'household'},
            ],
          });
          return response({'error': '分類儲存失敗 fixture'}, 503);
        default:
          throw StateError('Unexpected path ${request.url.path}');
      }
    });
    addTearDown(() async {
      ApiClient.testClientFactory = null;
      await ApiClient.instance.clearActiveLedger();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: TransactionDetailScreen(
          transaction: Txn.fromJson({...tx, 'linkedInvoice': summary}),
          onChanged: () => changed += 1,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final receipt = find.byType(TxReceipt);
    Finder inReceipt(String text) =>
        find.descendant(of: receipt, matching: find.text(text));
    final useOwn = trKey('featuresInvoicesUseTransactionCategory');
    expect(inReceipt('餐飲'), findsOneWidget);
    expect(inReceipt(useOwn), findsOneWidget);

    await tester.tap(inReceipt('飲料'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('家用品').last);
    await tester.pumpAndSettle();
    expect(patches, 1);
    expect(inReceipt(trKey('featuresInvoicesSaved')), findsOneWidget);
    expect(inReceipt('家用品'), findsOneWidget);
    expect(inReceipt(useOwn), findsNothing);
    expect(changed, 1, reason: '分類的金額變了，清單要跟著更新');

    // 伺服器沒有存成時，回到原本的分類並說明。
    await tester.tap(inReceipt('餅乾'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('家用品').last);
    await tester.pumpAndSettle();
    expect(patches, 2);
    expect(inReceipt(trKey('uiAppTxOffline')), findsOneWidget);
    expect(inReceipt('餐飲'), findsOneWidget);
    expect(changed, 1);
  });

  testWidgets('更多直接顯示入口，能搜尋並配合窄畫面與大字體重排', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Future<void> show(double width, double scale) async {
      await tester.binding.setSurfaceSize(Size(width, 1600));
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: MoreScreen(onLoggedOut: () {}, onLedgerChanged: () {}),
        ),
      );
      await tester.pumpAndSettle();
    }

    // 切換帳本固定在最上面，不管多寬都是單獨一列。
    final ledger = find.text(trKey('ledgerSwitchTitle'));
    final account = find.text(trKey('uiShellNavAccounts'));
    final budget = find.text(trKey('uiShellTabsBudget'));
    final goals = find.text(trKey('uiShellTabsGoals'));
    final search = find.byType(TextField);

    await show(390, 1);
    expect(tester.getCenter(ledger).dy, lessThan(tester.getCenter(account).dy));
    expect(tester.getCenter(budget).dy, tester.getCenter(goals).dy);
    expect(tester.getCenter(budget).dx, lessThan(tester.getCenter(goals).dx));
    await tester.enterText(search, '固定');
    await tester.pumpAndSettle();
    expect(find.text(trKey('navRecurring')), findsOneWidget);
    expect(account, findsNothing);
    await tester.tap(find.byTooltip(trKey('commonClear')));
    await tester.pumpAndSettle();
    expect(account, findsOneWidget);

    for (final (width, scale) in [(320.0, 1.0), (390.0, 1.5)]) {
      await show(width, scale);
      expect(
        tester.getCenter(ledger).dy,
        lessThan(tester.getCenter(account).dy),
      );
      expect(tester.getCenter(budget).dy, lessThan(tester.getCenter(goals).dy));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('發票、對帳、目標都在 App 裡打開', (tester) async {
    final opened = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (call) async {
        opened.add('${(call.arguments as Map)['url']}');
        return true;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MoreScreen(onLoggedOut: () {}, onLedgerChanged: () {}),
      ),
    );
    await tester.pumpAndSettle();
    for (final (key, page) in [
      ('featuresInvoicesTitle', InvoicesScreen),
      ('uiAppMoreReconcile', ReconciliationScreen),
    ]) {
      await tester.scrollUntilVisible(
        find.text(trKey(key)),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text(trKey(key)));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(page), findsOneWidget);
      Navigator.of(tester.element(find.byType(page))).pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    final goals = find.text(trKey('uiShellTabsGoals'));
    await tester.scrollUntilVisible(
      goals,
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(goals);
    await tester.pumpAndSettle();
    expect(
      tester.widget<PlanScreen>(find.byType(PlanScreen)).tab,
      PlanTab.goals,
    );
    expect(opened, hasLength(0));

    // 行事曆也是。
    Navigator.of(tester.element(find.byType(PlanScreen))).pop();
    await tester.pumpAndSettle();
    final calendar = find.text(trKey('uiAppMoreCalendar'));
    await tester.scrollUntilVisible(
      calendar,
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(calendar);
    await tester.pumpAndSettle();
    expect(find.byType(CalendarScreen), findsOneWidget);
    expect(opened, hasLength(0));
  });
}
