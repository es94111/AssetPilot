// 發票頁的圖。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'package:assetpilot/screens/invoices/invoices_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/settings_shots_test.dart'
    show draw, looks, settleOffline, tallIos, tallNarrow, tapText;
import '../ui/shots.dart';
import 'invoices_fixture.dart';

/// 明細在手機、最窄、大字、平板各看一次。
const _some = [
  (tallIos, Brightness.light, 1.0),
  (tallIos, Brightness.dark, 1.0),
  (Device.narrow, Brightness.light, 1.0),
  (Device.tablet, Brightness.light, 1.0),
  (tallNarrow, Brightness.light, 2.0),
];

void main() {
  late InvoicesServer server;
  setUp(() async {
    server = InvoicesServer();
    await server.install();
  });

  Widget page() => const InvoicesScreen();

  testWidgets('清單', (tester) async {
    await draw(tester, 'list', page, looks);
  });

  testWidgets('確認：候選、收據、分攤', (tester) async {
    await draw(
      tester,
      'decide',
      page,
      _some,
      act: () => tapText(tester, '好鄰居超市股份有限公司'),
    );
  });

  testWidgets('沒有像的支出，用日期找', (tester) async {
    server.expenses.addAll([
      tx('cup', '2026-12-22', 100, 'drink', 'cash', '拿鐵'),
      tx('bus', '2026-12-22', 30, 'metro', 'pay', ''),
    ]);
    await draw(
      tester,
      'find',
      page,
      _some.take(1),
      act: () async {
        await tapText(tester, '便利小站');
        await tapText(tester, '用日期找別的支出');
      },
    );
  });

  testWidgets('記成新的一筆', (tester) async {
    await draw(
      tester,
      'record',
      page,
      _some,
      act: () async {
        await tapText(tester, '轉角咖啡');
        await tapText(tester, '記成新的一筆');
      },
    );
  });

  testWidgets('已綁定，自己填品項金額', (tester) async {
    await draw(
      tester,
      'linked',
      page,
      _some,
      act: () async {
        await tapText(tester, '已綁定 1');
        await tapText(tester, '和風拉麵');
        await tapText(tester, '付款與品項分類');
        await tapText(tester, '自己填');
      },
    );
  });

  testWidgets('不處理、隱藏金額', (tester) async {
    await draw(
      tester,
      'skipped',
      page,
      _some.take(1),
      act: () async {
        await tapText(tester, '不處理 1');
        await tapText(tester, '停車場');
      },
    );
    await setAmountsHidden(true);
    await draw(
      tester,
      'hidden',
      page,
      _some.take(1),
      act: () => tapText(tester, '好鄰居超市股份有限公司'),
    );
    await draw(tester, 'hidden-list', page, _some.take(1));
  });

  testWidgets('更新的結果與發票設定', (tester) async {
    server.synced = {'imported': 12, 'matched': 9};
    await draw(
      tester,
      'synced',
      page,
      _some.take(2),
      act: () => tapText(tester, '更新發票'),
    );
    Future<void> settings() async {
      await tester.tap(find.byTooltip('發票設定'));
      await settle(tester);
    }

    await draw(tester, 'settings', page, _some, act: settings);
    await draw(
      tester,
      'disconnect',
      page,
      _some.take(1),
      act: () async {
        await settings();
        await tapText(tester, '解除連線');
      },
    );
  });

  testWidgets('還沒連線、沒有發票、伺服器不能連', (tester) async {
    server.connected = false;
    await draw(tester, 'unconnected', page, _some.take(1));
    server.slips = [];
    await draw(tester, 'nothing', page, _some.take(1));
    server.connected = true;
    await draw(tester, 'nothing-yet', page, _some.take(1));
    server
      ..connected = false
      ..configured = false;
    await draw(tester, 'server', page, _some.take(1));
  });

  testWidgets('離線、共用帳本', (tester) async {
    server.down = true;
    await draw(
      tester,
      'offline',
      page,
      _some.take(1),
      act: () => settleOffline(tester),
    );
    await server.install(ledger: 'home');
    await draw(tester, 'shared', page, _some.take(1));
  });
}
