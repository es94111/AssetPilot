// 在共用帳本填到一半時點通知：表單留著、寫出會記到哪一本，存的時候也真的記到那本。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/accounts/account_form.dart';
import 'package:assetpilot/screens/accounts/accounts_store.dart';
import 'package:assetpilot/screens/accounts/rates_screen.dart';
import 'package:assetpilot/screens/accounts/repay_screen.dart';
import 'package:assetpilot/screens/budgets_screen.dart';
import 'package:assetpilot/screens/categories/category_arrange.dart';
import 'package:assetpilot/screens/categories/category_form.dart';
import 'package:assetpilot/screens/drafts/draft_edit_screen.dart';
import 'package:assetpilot/screens/home/home_data.dart';
import 'package:assetpilot/screens/home/home_editor.dart';
import 'package:assetpilot/screens/ledger_screen.dart';
import 'package:assetpilot/screens/plan/budget_history.dart';
import 'package:assetpilot/screens/plan/budget_setup.dart';
import 'package:assetpilot/screens/plan/budget_source.dart';
import 'package:assetpilot/screens/plan/goal_form.dart';
import 'package:assetpilot/screens/plan/loan_form.dart';
import 'package:assetpilot/screens/plan/plan_amount.dart';
import 'package:assetpilot/screens/plan/recurring_form.dart';
import 'package:assetpilot/screens/reports/schedule_form.dart';
import 'package:assetpilot/screens/reports/schedule_source.dart';
import 'package:assetpilot/screens/settings/edit_sheet.dart';
import 'package:assetpilot/screens/stock_settings_screen.dart';
import 'package:assetpilot/screens/stocks/dividend_form_screen.dart';
import 'package:assetpilot/screens/stocks/invest_models.dart';
import 'package:assetpilot/screens/stocks/plan_form_screen.dart';
import 'package:assetpilot/screens/stocks/stock_form_screen.dart';
import 'package:assetpilot/screens/stocks/trade_form_screen.dart';
import 'package:assetpilot/screens/transaction_detail_screen.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:assetpilot/screens/transactions/tx_refs.dart';
import 'package:assetpilot/offline/offline_draft_core.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'accounts/fixture.dart' show account;
import 'home/fixture.dart' show demo;
import 'link_fixture.dart';
import 'stocks/invest_rows.dart' show stock;

void main() {
  testWidgets('點通知換回個人帳本時，填到一半的留著，也存回原本那本', (tester) async {
    final app = LinkedApp(tester);
    final api = ApiClient.instance;
    bool family(http.Request r) =>
        r.headers[ApiClient.ledgerHeader] == 'family';
    const dinner = {
      'id': 'f1',
      'type': 'expense',
      'amount': 777,
      'date': '2026-12-20',
      'note': '家裡聚餐',
      'accountId': 'fa',
      'categoryId': 'fc1',
      'updatedAt': 5,
    };
    const familyCategories = [
      {'id': 'fc', 'name': '飲食', 'type': 'expense'},
      {'id': 'fc1', 'name': '晚餐', 'type': 'expense', 'parentId': 'fc'},
    ];
    final settings = <String, Object>{
      'feeRate': .001425,
      'feeDiscount': 1,
      'feeMinLot': 20,
      'feeMinOdd': 1,
      'sellTaxRateStock': .003,
      'sellTaxRateEtf': .001,
      'sellTaxRateWarrant': .001,
      'sellTaxMin': 1,
    };
    app.server.others
      ..['/api/transactions/f1'] = ((_) => dinner)
      ..['/api/transactions'] = ((r) => r.method == 'POST'
          ? {'id': 'new'}
          : {'data': <Object>[], 'totalPages': 0})
      ..['/api/accounts'] = ((r) => r.method == 'POST'
          ? {'id': 'new'}
          : family(r)
          ? [
              account('fa', '家裡現金', 'cash', 5000),
              account('fb', '家裡銀行', 'bank', 5000),
              account('fd', '家裡的卡', 'credit_card', -300),
            ]
          : [account('pa', '我的現金', 'cash', 100)])
      ..['/api/categories'] = ((r) => family(r)
          ? familyCategories
          : [
              {'id': 'pc', 'name': '我的餐費', 'type': 'expense'},
            ])
      ..['/api/stock-settings'] = ((_) => settings)
      ..['/api/exchange-rates'] = ((r) => {
        'rates': [
          {'currency': 'USD', 'rateToTwd': family(r) ? 32 : 30},
        ],
        'settings': <String, Object>{},
      });
    await app.open(ledger: 'family', login: true);

    Iterable<http.Request> writes() =>
        app.server.requests.where((r) => r.method != 'GET');

    Future<void> notice() async {
      await app.tap('budget');
      expect(find.byType(BudgetsScreen), findsOneWidget);
      expect(api.isPersonalLedger, isTrue);
      await tester.pump(const Duration(seconds: 6));
      await app.settle();
      await app.back();
      app.server.requests.clear();
    }

    Future<void> again() async {
      app.navigator.popUntil((route) => route.isFirst);
      await tester.pump(const Duration(seconds: 6));
      await api.setActiveLedgerId('family');
      await app.settle();
    }

    Future<void> push(Widget page) async {
      unawaited(
        app.navigator.push<Object?>(MaterialPageRoute(builder: (_) => page)),
      );
      await app.settle();
    }

    final note = find.byKey(const ValueKey('add-ledger'));

    // 從家裡的明細「再記一筆」：明細關掉，表單留著，存到家裡。
    await push(TransactionDetailScreen(transaction: Txn.fromJson(dinner)));
    await tester.tap(find.text('再記一筆'));
    await app.settle();
    await notice();
    expect(app.count(TransactionDetailScreen), 0);
    expect(find.byType(TransactionFormScreen), findsOneWidget);
    expect(tester.widget<Text>(note).data, '記到家裡');
    await tester.tap(find.text('存好'));
    await app.settle();
    final saved = app.server.to('/api/transactions', 'POST').single;
    expect(family(saved), isTrue);
    expect(saved.body, allOf(contains('777'), contains('"fa"')));
    await again();

    // 帳戶：打了名字，留著，存到家裡。
    await push(const AccountFormScreen(accounts: []));
    await tester.enterText(find.byType(EditableText).first, '家裡存款');
    await notice();
    expect(find.text('家裡存款'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('account-save')));
    await app.settle();
    final opened = app.server.to('/api/accounts', 'POST').single;
    expect(family(opened), isTrue);
    expect(opened.body, contains('家裡存款'));
    await again();

    // 每一種表單都留著，也都寫出會記到哪裡。
    final refs = await api.inLedger('family', TxRefs.load);
    final categories = [
      for (final row in familyCategories) Category.fromJson(row),
    ];
    final tsmc = Holding.fromJson(stock('2330', '台積電', 100, 1000));
    final now = DateTime.utc(2026, 12, 24);
    for (final form in <Widget>[
      const TransactionFormScreen(),
      TransactionFormScreen(existing: Txn.fromJson(dinner)),
      const StockFormScreen(),
      TradeFormScreen(stocks: [tsmc], stock: tsmc),
      DividendFormScreen(stocks: [tsmc], stock: tsmc),
      PlanFormScreen(stocks: [tsmc], stock: tsmc),
      GoalFormScreen(refs: refs),
      const LoanFormScreen(),
      RecurringFormScreen(refs: refs),
      CategoryFormScreen(
        existing: categories.first,
        type: 'expense',
        all: categories,
      ),
      CategoryArrangeScreen(
        kind: 'expense',
        groups: [
          (parent: categories.first, children: [categories.last]),
        ],
      ),
      BudgetSetupScreen(
        data: BudgetMonth(
          home: HomeData.fromJson(demo('home')),
          budgets: const [],
          previous: const [],
          categories: const {},
          recurring: const [],
        ),
        history: Future.value(BudgetHistory.none),
      ),
      RepayScreen(
        accounts: [
          Account.fromJson(account('fb', '家裡銀行', 'bank', 5000)),
          Account.fromJson(account('fd', '家裡的卡', 'credit_card', -300)),
        ],
      ),
      DraftEditScreen(
        draft: OfflineDraft(
          clientRef: 'draft-1',
          kind: OfflineDraftKind.transaction,
          ledgerId: 'family',
          payload: dinner,
          status: OfflineDraftStatus.failed,
          createdAt: now,
          updatedAt: now,
        ),
      ),
    ]) {
      final name = '${form.runtimeType}';
      await push(form);
      expect(app.count(form.runtimeType), 1, reason: name);
      await notice();
      expect(find.byType(form.runtimeType), findsOneWidget, reason: name);
      expect(tester.widget<Text>(note).data, '記到家裡', reason: name);
      expect(writes(), isEmpty, reason: name);
      if (form is CategoryFormScreen) {
        // 刪除和新增子分類是回到分類頁才做的，那一頁已經是個人帳本。
        expect(find.byIcon(ApIcons.trash2), findsNothing);
        expect(find.byIcon(ApIcons.plus), findsNothing);
      }
      await again();
    }

    // 報表寄送自己選帳本，不寫會記到哪裡，但一樣留著。
    await push(const ScheduleFormScreen(book: ScheduleBook([], [], null)));
    await notice();
    expect(find.byType(ScheduleFormScreen), findsOneWidget);
    expect(note, findsNothing);
    await again();

    // 改過的股票設定留著，存到家裡。
    await push(const StockSettingsScreen());
    await tester.enterText(find.byType(EditableText).first, '0.1');
    await tester.pump();
    await notice();
    expect(tester.widget<Text>(note).data, '記到家裡');
    await tester.ensureVisible(find.byKey(const ValueKey('settings-save')));
    await tester.tap(find.byKey(const ValueKey('settings-save')));
    await app.settle();
    expect(writes(), isNotEmpty);
    expect(writes().every(family), isTrue);
    await again();

    // 匯率：打到一半時連同後面那頁留著，沒在打就關掉。
    final store = AccountsStore();
    addTearDown(store.dispose);
    await push(RatesScreen(store: store));
    await notice();
    expect(app.count(RatesScreen), 0);
    await again();
    await push(RatesScreen(store: store));
    await tester.tap(find.text('新增匯率'));
    await app.settle();
    await tester.enterText(find.byType(EditableText).last, '4.5');
    await notice();
    expect(find.text('4.5'), findsOneWidget);
    expect(app.count(RatesScreen), 1);
    await again();

    // 改預算金額的面板。
    unawaited(
      pickAmount(
        app.navigator.context,
        title: '改預算',
        value: 1234,
        onSave: (_) async => null,
      ),
    );
    await app.settle();
    await notice();
    expect(find.text('改預算'), findsOneWidget);
    expect(tester.widget<Text>(note).data, '記到家裡');
    await again();

    // 和帳本無關的設定，打的字也留著。
    unawaited(
      openSheet<void>(
        app.navigator.context,
        (context) => EditSheet(
          page: context,
          title: '改名字',
          submitLabel: '存好',
          save: () async {},
          onSaved: () {},
          children: const [ApField(label: '名字')],
        ),
      ),
    );
    await app.settle();
    await tester.enterText(find.byType(EditableText).last, '小明');
    await notice();
    expect(find.text('小明'), findsOneWidget);
    await again();

    // 邀請還沒按加入。清單上的「現在用這本」跟著換。
    await app.link('assetpilot://ledger/invite?token=abc');
    await notice();
    expect(find.byType(LedgerScreen), findsOneWidget);
    await again();

    // 編輯首頁：首頁已經重建了，按儲存還是存得到。
    await tester.tap(find.text('首頁').last);
    await app.settle();
    await tester.ensureVisible(find.text('編輯首頁'));
    await app.settle();
    await tester.tap(find.text('編輯首頁'));
    await app.settle();
    await tester.tap(find.byType(ApSwitch).first);
    await app.settle();
    await notice();
    expect(find.byType(HomeEditor), findsOneWidget);
    await tester.tap(find.text('儲存'));
    await app.settle();
    expect(app.server.to('/api/user/settings/home', 'PUT'), isNotEmpty);
    await tester.pump(const Duration(seconds: 10));
  });
}
