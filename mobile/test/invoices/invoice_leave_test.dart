// 平板並排時，存到一半改看別張、或舊的回應比較慢到：不出錯、不漏說結果、不蓋掉新的內容。
import 'dart:async';

import 'package:assetpilot/offline/connectivity_service.dart';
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
      Slip(
        'old$run',
        '2026-10-20',
        390,
        '和風拉麵',
        number: 'CD10000004',
        linked: 'dinner',
      ),
    ];
    await server.install();
  });

  Slip cup() => server.slip('cup$run');
  Iterable<Json> booked() =>
      server.expenses.where((row) => '${row['id']}'.startsWith('new'));

  Future<void> record(WidgetTester tester) async {
    await openPage(
      tester,
      const InvoicesScreen(),
      size: const Size(1000, 2400),
    );
    await press(tester, '開始確認');
    await press(tester, '記成新的一筆');
  }

  testWidgets('記到一半改看別張：照樣記好綁上，不出錯也不跳走', (tester) async {
    await record(tester);
    final hold = server.held[_create] = Completer();
    await press(tester, '存好並綁定');
    await press(tester, find.text('便利小站').first);
    hold.complete();
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(booked(), hasLength(1));
    expect(cup().linked, booked().single['id']);
    expect(has('也綁上發票了'), findsOneWidget);
    expect(find.text('是哪一筆支出？'), findsOneWidget);
  });

  testWidgets('記到一半改看別張，後來沒收到回應：用提示說不確定', (tester) async {
    await record(tester);
    final hold = server.held[_create] = Completer();
    server.lost.add(_create);
    await press(tester, '存好並綁定');
    await press(tester, find.text('便利小站').first);
    hold.complete();
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(has('不確定有沒有記好'), findsOneWidget);
  });

  testWidgets('不確定有沒有記好時斷線：仍然說不確定，不說還沒有送出', (tester) async {
    await record(tester);
    server.lost.add(_create);
    await press(tester, '存好並綁定');
    expect(has('不確定有沒有記好'), findsOneWidget);
    ConnectivityService.instance.isOnline.value = false;
    server.down = true;
    await press(tester, '存好並綁定');
    expect(has('還沒有送出'), findsNothing);
    expect(has('不確定有沒有記好'), findsOneWidget);
    expect(booked(), hasLength(1));
    // 讀取失敗會隔兩秒自己再試一次。
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('看完支出回來重讀得慢，這時解除綁定：舊的內容不會蓋回來', (tester) async {
    await openPage(
      tester,
      const InvoicesScreen(),
      size: const Size(1000, 2400),
    );
    await press(tester, find.text('已綁定 1').last);
    await press(tester, find.text('和風拉麵').first);
    await press(tester, find.text('和風拉麵').last);
    server.slow['GET /api/invoices/old$run'] = Completer();
    final late = server.slow['GET /api/invoices/old$run']!;
    await press(tester, find.byTooltip('返回').last);
    await press(tester, '解除綁定');
    expect(server.slip('old$run').linked, isNull);
    expect(find.text('是哪一筆支出？'), findsOneWidget);
    late.complete();
    await settle(tester);
    expect(find.text('是哪一筆支出？'), findsOneWidget);
    expect(find.text('解除綁定'), findsNothing);
  });
}
