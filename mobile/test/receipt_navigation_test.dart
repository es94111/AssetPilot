import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/more_screen.dart';
import 'package:assetpilot/screens/transaction_invoice_sheet.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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
