// 匯入匯出的圖。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/transfer/transfer_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../reports/report_shell.dart';
import '../settings/settings_shots_test.dart' show looks, tallIos, tallNarrow;
import 'fixture.dart';

const _mixed =
    '交易日,花費金額,付款方式,說明,說明,發票號碼\r\n'
    '115/12/24,120,錢包,午餐便當,公司附近,AB12345678\r\n'
    '115/12/23,"1,680",台新信用卡玫瑰卡,一段很長很長的備註，看看會不會把畫面撐開,,AB12345679\r\n'
    '看不懂,80,錢包,晚餐,,\r\n115/12/22,123456789,錢包,訂金,,\r\n';

void main() {
  late TransferServer server;

  setUp(() async {
    server = TransferServer()..beAdmin();
    await server.install();
    await ApiClient.instance.init();
  });

  Future<void> draw(
    WidgetTester tester,
    String name,
    Iterable<(Device, Brightness, double)> looks, {
    Future<void> Function()? act,
    String? ledgerId,
  }) async {
    await tester.runAsync(loadSystemFont);
    for (final (device, look, scale) in looks) {
      await shoot(
        tester,
        name,
        device,
        PageShell(TransferScreen(key: UniqueKey(), ledgerId: ledgerId)),
        brightness: look,
        textScale: scale,
        act: () async {
          await settleFiles(tester);
          await act?.call();
        },
      );
    }
  }

  Future<void> choose(WidgetTester tester, String content) async {
    server.willPick(content, name: '別的 App 2026 年匯出.csv');
    await pressFiles(tester, '選擇 CSV 檔案');
  }

  Future<void> asExpense(WidgetTester tester) async {
    await press(tester, '欄位對應');
    await press(tester, '選擇一欄');
    await press(tester, '每一筆都是支出');
    Navigator.of(tester.element(find.text('類型（必填）'))).pop();
    await settleFiles(tester);
  }

  const some = [
    (tallIos, Brightness.light, 1.0),
    (tallIos, Brightness.dark, 1.0),
    (tallNarrow, Brightness.light, 2.0),
    (Device.tablet, Brightness.light, 1.0),
  ];

  testWidgets('一開始', (tester) => draw(tester, 'transfer', looks));

  testWidgets('選好檔案，還缺一欄', (tester) async {
    await draw(
      tester,
      'transfer-missing',
      some.take(1),
      act: () => choose(tester, _mixed),
    );
  });

  testWidgets('對應欄位', (tester) async {
    await draw(
      tester,
      'transfer-map',
      [
        (Device.iphone, Brightness.light, 1.0),
        (tallNarrow, Brightness.dark, 2.0),
      ],
      act: () async {
        await choose(tester, _mixed);
        await press(tester, '欄位對應');
      },
    );
  });

  testWidgets('預覽', (tester) async {
    await draw(
      tester,
      'transfer-preview',
      some,
      act: () async {
        await choose(tester, _mixed);
        await asExpense(tester);
      },
    );
  });

  testWidgets('匯入中', (tester) async {
    server.importAnswer = (_, _) => Completer<http.Response>().future;
    await draw(
      tester,
      'transfer-sending',
      some.take(1),
      act: () async {
        await choose(tester, '${header}2026-01-02,支出,5,錢包,午餐\r\n');
        server.progress = {
          'active': true,
          'processed': 500,
          'total': 2000,
          'phase': 'writing',
          'completedAt': null,
        };
        await press(tester, '匯入 1 筆');
        await settleFiles(tester);
      },
    );
    await tester.pump(const Duration(minutes: 7));
    await tester.pump(const Duration(minutes: 7));
  });

  testWidgets('結果', (tester) async {
    await draw(
      tester,
      'transfer-result',
      some,
      act: () async {
        await choose(
          tester,
          '${header}2026-01-02,支出,5,錢包,午餐\r\n${'壞,支出,1,,\r\n' * 7}',
        );
        await press(tester, '匯入 1 筆');
        await settleFiles(tester);
      },
    );
  });

  testWidgets('只匯出要刪的那本', (tester) async {
    await draw(tester, 'transfer-ledger', some, ledgerId: 'home');
  });
}
