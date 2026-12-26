// 照發票記成新的一筆：只記一筆，記好就綁上，可以復原。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/invoices/invoices_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'invoices_fixture.dart';

const _create = 'POST /api/transactions';

void main() {
  late InvoicesServer server;
  var run = 0;
  setUp(() async {
    server = InvoicesServer();
    // 識別碼跟著發票留在 App 裡，每個測試用不同的發票。
    run++;
    server.slips = [
      Slip('cup$run', '2026-12-22', 130, '轉角咖啡', number: 'CD10000003'),
      Slip('next$run', '2026-12-21', 64, '便利小站', number: 'CD10000002'),
    ];
    await server.install();
  });

  Slip cup() => server.slip('cup$run');
  List<Json> booked() => [
    for (final row in server.expenses)
      if ('${row['id']}'.startsWith('new')) row,
  ];

  Future<void> form(WidgetTester tester) async {
    await openPage(tester, const InvoicesScreen(), size: const Size(400, 2400));
    await press(tester, '開始確認');
    await press(tester, '記成新的一筆');
  }

  testWidgets('照上次在這家店的紀錄填好，記好就綁上並看下一張', (tester) async {
    await form(tester);
    expect(has('照你上次在這家店的紀錄填好了'), findsOneWidget);
    expect(has('飲料'), findsOneWidget);
    expect(find.text('行動支付'), findsOneWidget);
    await press(tester, '存好並綁定');
    final row = booked().single;
    expect(
      [
        for (final key in ['date', 'amount', 'categoryId', 'accountId', 'note'])
          row[key],
      ],
      ['2026-12-22', 130, 'drink', 'pay', '轉角咖啡'],
    );
    expect(cup().linked, row['id']);
    expect(find.text('便利小站'), findsWidgets);
    expect(has('也綁上發票了'), findsOneWidget);

    await press(tester, '復原');
    expect(booked(), isEmpty);
    expect(cup().linked, isNull);
    expect(has('剛記的那一筆刪掉了'), findsOneWidget);
  });

  testWidgets('在「全部」記好再復原，明細不會還寫著已經綁定', (tester) async {
    await openPage(tester, const InvoicesScreen(), size: const Size(400, 2400));
    await press(tester, '全部 2');
    await press(tester, '轉角咖啡');
    await press(tester, '記成新的一筆');
    await press(tester, '存好並綁定');
    expect(find.text('綁到這筆支出'), findsOneWidget);

    await press(tester, '復原');
    expect(cup().linked, isNull);
    expect(find.text('解除綁定'), findsNothing);
    expect(find.text('記成新的一筆'), findsOneWidget);
    // 明細還開著，換帳本時關頁面會用到已經收掉的畫面，所以先關。
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('回應遺失後再按一次，不會記成兩筆', (tester) async {
    await form(tester);
    server.lost.add(_create);
    await press(tester, '存好並綁定');
    expect(has('不確定有沒有記好'), findsOneWidget);
    expect(find.text('轉角咖啡'), findsWidgets);
    await press(tester, '存好並綁定');
    expect(booked(), hasLength(1));
    expect(cup().linked, booked().single['id']);
    final refs = {for (final body in server.sent(_create)) body['clientRef']};
    expect(refs, hasLength(1));
  });

  testWidgets('回應遺失後關掉、改了金額再存，還是同一筆而且是新的金額', (tester) async {
    await form(tester);
    server.lost.add(_create);
    await press(tester, '存好並綁定');
    await press(tester, '取消');
    await press(tester, '記成新的一筆');
    await type(tester, '實付金額', '100');
    await press(tester, '存好並綁定');
    expect(booked().single['amount'], 100);
    expect(cup().linked, booked().single['id']);
  });

  testWidgets('記好了但沒綁上：再試只綁，不會再記一筆', (tester) async {
    await form(tester);
    server.stuck['PATCH /api/invoices/cup$run'] = (500, {'error': 'x'});
    await press(tester, '存好並綁定');
    expect(has('這一筆已經記好了，只是還沒綁上發票'), findsOneWidget);
    server.stuck.clear();
    await press(tester, '再綁一次');
    expect(booked(), hasLength(1));
    expect(server.to(_create), hasLength(1));
    expect(cup().linked, booked().single['id']);
  });

  testWidgets('金額要是大於 0 的整數', (tester) async {
    await form(tester);
    for (final text in ['', '0', '12.5', '-3']) {
      await type(tester, '實付金額', text);
      await press(tester, '存好並綁定');
      expect(find.text('請填大於 0 的整數金額'), findsOneWidget, reason: text);
    }
    expect(server.writes, isEmpty);
  });

  testWidgets('伺服器拒絕時說原因，內容留著', (tester) async {
    await form(tester);
    server.refused[_create] = (400, {'error': '交易必須指派至子分類'});
    await press(tester, '存好並綁定');
    expect(has('交易必須指派至子分類'), findsOneWidget);
    await press(tester, '存好並綁定');
    expect(booked(), hasLength(1));
  });

  testWidgets('分類和帳戶讀不到時先不記，讀到再存', (tester) async {
    server.stuck['GET /api/accounts'] = (500, {'error': 'x'});
    await form(tester);
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    await press(tester, '存好並綁定');
    expect(server.writes, isEmpty);
    server.stuck.clear();
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    if (find.text('再試一次').evaluate().isNotEmpty) await press(tester, '再試一次');
    await press(tester, '存好並綁定');
    expect(booked(), hasLength(1));
  });

  testWidgets('已經換到別的帳本就不記', (tester) async {
    await form(tester);
    await ApiClient.instance.setActiveLedgerId('home');
    await settle(tester);
    expect(find.text('存好並綁定'), findsNothing);
    expect(server.writes, isEmpty);
  });
}
