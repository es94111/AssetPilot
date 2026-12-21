import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/more_screen.dart';
import 'package:assetpilot/screens/transaction_invoice_sheet.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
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
  testWidgets('交易卡片按需載入發票，可重試並刷新已解除的綁定', (tester) async {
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
              {...tx, 'id': 'legacy', 'note': '舊版交易'},
            ],
          });
        case '/api/categories':
        case '/api/accounts':
          return released ? response({'error': 'fixture'}, 500) : response([]);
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

    await tester.pumpWidget(const MaterialApp(home: TransactionsScreen()));
    await tester.pumpAndSettle();
    final open = find.text('AB00150120 · 店家未提供');
    expect(open, findsOneWidget);
    expect(find.text('舊版交易'), findsOneWidget);
    expect(details, 0);

    await tester.tap(open);
    await tester.pumpAndSettle();
    final sheet = find.byType(TransactionInvoiceSheet);
    expect(sheet, findsOneWidget);
    expect(find.text('目前無法載入發票明細。'), findsOneWidget);
    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();
    for (final amount in ['NT\$ 150', 'NT\$ 120', 'NT\$ 30']) {
      expect(
        find.descendant(of: sheet, matching: find.text(amount)),
        findsOneWidget,
      );
    }
    expect(find.text(trKey('featuresInvoicesNoItems')), findsOneWidget);
    await tester.tap(find.byTooltip(trKey('featuresInvoicesCloseDetail')));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(open, findsOneWidget);

    released = true;
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text(trKey('featuresInvoicesBindingChanged')), findsOneWidget);
    expect(
      find.text(trKey('featuresInvoicesTransactionsRefreshFailed')),
      findsOneWidget,
    );
    expect(
      find.byType(TransactionInvoiceButton, skipOffstage: false),
      findsNothing,
    );
    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();
    expect(refreshes, 2);
    expect(
      find.text(trKey('featuresInvoicesTransactionsRefreshFailed')),
      findsNothing,
    );
    await tester.tap(find.byTooltip(trKey('featuresInvoicesCloseDetail')));
    await tester.pumpAndSettle();
    expect(open, findsNothing);
    expect(find.text('發票交易'), findsOneWidget);
  });

  testWidgets('交易發票明細可單獨調整品項分類，失敗時還原', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    SharedPreferences.setMockInitialValues({});
    await ApiClient.instance.setActiveLedgerId('personal:fixture');
    var transactionLoads = 0;
    var patches = 0;
    final summary = {
      'id': 'receipt',
      'invoiceNumber': 'AB00150120',
      'sellerName': '發票驗收商店',
    };
    Map<String, dynamic> detail(String? cookieCategory, String? drinkCategory) => {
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
        case '/api/transactions':
          transactionLoads += 1;
          return response({
            'data': [
              {
                'id': 'tx',
                'type': 'expense',
                'date': '2026-11-13',
                'amount': 120,
                'note': '發票交易',
                'linkedInvoice': summary,
              },
            ],
          });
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

    await tester.pumpWidget(const MaterialApp(home: TransactionsScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AB00150120 · 發票驗收商店'));
    await tester.pumpAndSettle();

    final dropdowns = find.byType(DropdownButtonFormField<String?>);
    expect(dropdowns, findsNWidgets(2));
    expect(
      find.descendant(of: dropdowns.first, matching: find.text('餐飲')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: dropdowns.last,
        matching: find.text(trKey('featuresInvoicesUseTransactionCategory')),
      ),
      findsOneWidget,
    );

    await tester.ensureVisible(dropdowns.last);
    await tester.tap(dropdowns.last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('家用品').last);
    await tester.pumpAndSettle();
    expect(find.text(trKey('featuresInvoicesSaved')), findsOneWidget);
    expect(
      find.descendant(of: dropdowns.last, matching: find.text('家用品')),
      findsOneWidget,
    );

    await tester.ensureVisible(dropdowns.first);
    await tester.tap(dropdowns.first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('家用品').last);
    await tester.pumpAndSettle();
    expect(find.text('分類儲存失敗 fixture'), findsOneWidget);
    expect(
      find.descendant(of: dropdowns.first, matching: find.text('餐飲')),
      findsOneWidget,
    );

    final loadsBeforeClose = transactionLoads;
    await tester.tap(find.byTooltip(trKey('featuresInvoicesCloseDetail')));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionInvoiceSheet), findsNothing);
    expect(transactionLoads, greaterThan(loadsBeforeClose));
  });

  testWidgets('更多直接顯示入口，能搜尋並配合窄畫面與大字體重排', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Future<void> show(double width, double scale) async {
      await tester.binding.setSurfaceSize(Size(width, 900));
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

    final ledger = find.text(trKey('ledgerSwitchTitle'));
    final account = find.text(trKey('navAccounts'));
    final search = find.byType(TextField);

    await show(390, 1);
    expect(tester.getCenter(ledger).dy, tester.getCenter(account).dy);
    expect(tester.getCenter(ledger).dx, lessThan(tester.getCenter(account).dx));
    await tester.enterText(search, '固定');
    await tester.pumpAndSettle();
    expect(find.text(trKey('navRecurring')), findsOneWidget);
    expect(account, findsNothing);
    await tester.tap(find.byTooltip(trKey('commonClear')));
    await tester.pumpAndSettle();
    expect(account, findsOneWidget);

    await show(320, 1);
    expect(tester.getCenter(ledger).dy, lessThan(tester.getCenter(account).dy));
    await show(390, 1.5);
    expect(tester.getCenter(ledger).dy, lessThan(tester.getCenter(account).dy));
    expect(tester.takeException(), isNull);
  });
}
