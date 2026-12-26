// 發票存摺的連線設定與更新發票，還有清單的分頁、搜尋與讀取失敗。
import 'dart:async';

import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/screens/invoices/invoices_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'invoices_fixture.dart';

const _sync = 'POST /api/invoices/sync';
const _save = 'PUT /api/invoices/settings';

void main() {
  late InvoicesServer server;
  setUp(() async {
    server = InvoicesServer();
    await server.install();
  });

  Future<void> open(WidgetTester tester) =>
      openPage(tester, const InvoicesScreen(), size: const Size(400, 9000));

  /// 讀取失敗會隔兩秒自己再試一次。
  Future<void> wait(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
  }

  Finder tokenField() => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.obscureText,
  );

  group('更新發票', () {
    testWidgets('拿到新的：說多了幾張、自動綁了幾張，清單跟著更新', (tester) async {
      await open(tester);
      server.synced = {'imported': 2, 'matched': 1};
      final hold = server.held[_sync] = Completer();
      await press(tester, find.widgetWithText(TextButton, '更新發票'));
      expect(has('正在向發票存摺拿資料'), findsOneWidget);
      server.slips.add(Slip('fresh', '2026-12-24', 75, '新來的店'));
      hold.complete();
      await settle(tester);
      expect(has('115 年 11–12 月多了 2 張發票'), findsOneWidget);
      expect(has('有 1 張自動綁到'), findsOneWidget);
      expect(find.text('新來的店'), findsOneWidget);
      expect(server.sent(_sync), [
        {'period': '11512'},
      ]);
    });

    testWidgets('可以選別期；沒有新的也說清楚', (tester) async {
      await open(tester);
      await press(tester, find.text('115 年 11–12 月').first);
      await press(tester, '115 年 9–10 月');
      await press(tester, find.widgetWithText(TextButton, '更新發票'));
      expect(has('115 年 9–10 月沒有新的發票'), findsOneWidget);
      expect(server.sent(_sync).single['period'], '11510');
    });

    for (final (name, status, code, message, expected) in [
      (
        '別的裝置正在更新',
        409,
        'InvoiceSyncInProgress',
        '發票正在同步，請稍後再試',
        ['正在更新中', '另一個分頁或裝置已經開始更新'],
      ),
      (
        '金鑰到期要重新設定',
        422,
        'InvoiceProviderAuthorization',
        '發票存摺金鑰無效或已到期，請重新設定',
        ['的發票沒有更新', '金鑰無效或已到期'],
      ),
      (
        '發票存摺連不上，確定沒有更新',
        502,
        'InvoiceProviderUnavailable',
        '目前無法連線到發票存摺，請稍後再試',
        ['的發票沒有更新', '目前無法連線到發票存摺'],
      ),
      ('伺服器壞掉，不確定有沒有更新', 500, '', '內部錯誤', ['不確定有沒有更新完', '再更新一次，不會重複']),
    ]) {
      testWidgets(name, (tester) async {
        await open(tester);
        server.refused[_sync] = (status, {'error': message, 'code': code});
        await press(tester, find.widgetWithText(TextButton, '更新發票'));
        for (final text in expected) {
          expect(has(text), findsOneWidget, reason: text);
        }
        expect(server.to(_sync), hasLength(1));
      });
    }

    testWidgets('沒有網路時不送出', (tester) async {
      await open(tester);
      ConnectivityService.instance.isOnline.value = false;
      await press(tester, find.widgetWithText(TextButton, '更新發票'));
      expect(has('還沒有送出'), findsOneWidget);
      expect(server.to(_sync), isEmpty);
    });
  });

  group('發票設定', () {
    testWidgets('第一次連線：金鑰遮住、只送給伺服器，關掉就清掉', (tester) async {
      server
        ..connected = false
        ..slips = [];
      await open(tester);
      expect(find.text('還沒有發票'), findsOneWidget);
      expect(find.text('待確認 0'), findsNothing);
      await press(tester, '設定連線');
      await tester.enterText(tokenField(), ' inv_secret ');
      await press(tester, '自己填');
      await press(tester, '存好設定');
      expect(server.sent(_save), [
        {'allocationMethod': 'manual', 'token': 'inv_secret'},
      ]);
      expect(find.text('發票設定已存好'), findsOneWidget);
      expect(find.widgetWithText(TextButton, '更新發票'), findsOneWidget);

      await press(tester, find.byTooltip('發票設定'));
      expect(tester.widget<TextField>(tokenField()).controller!.text, '');
      expect(find.text('已經存好了'), findsOneWidget);
      expect(has('inv_secret'), findsNothing);
    });

    testWidgets('留白就沿用原本的金鑰', (tester) async {
      await open(tester);
      await press(tester, find.byTooltip('發票設定'));
      await press(tester, '自己填');
      await press(tester, '存好設定');
      expect(server.sent(_save), [
        {'allocationMethod': 'manual'},
      ]);
    });

    testWidgets('沒收到回應：說不確定，重讀現在的狀態', (tester) async {
      server.connected = false;
      await open(tester);
      await press(tester, '設定連線');
      await tester.enterText(tokenField(), 'inv_secret');
      server.lost.add(_save);
      await press(tester, '存好設定');
      expect(has('不確定有沒有存好'), findsOneWidget);
      expect(find.text('解除連線'), findsOneWidget);
    });

    testWidgets('解除連線要再確認一次，發票都留著', (tester) async {
      await open(tester);
      await press(tester, find.byTooltip('發票設定'));
      await press(tester, '解除連線');
      expect(server.writes, isEmpty);
      expect(has('已經拿到的發票和綁定都會留著'), findsOneWidget);
      await press(tester, '解除連線');
      expect(server.connected, isFalse);
      expect(has('原本的發票都還在'), findsOneWidget);
      expect(find.text('還沒有連上發票存摺', findRichText: true), findsNothing);
      expect(has('連上之後，載具裡的發票'), findsOneWidget);
      expect(has('3 張發票待確認'), findsOneWidget);
    });

    testWidgets('伺服器還沒設定加密金鑰：說明原因，不能填金鑰', (tester) async {
      server
        ..configured = false
        ..connected = false;
      await open(tester);
      expect(has('這台伺服器還不能連發票存摺'), findsOneWidget);
      await press(tester, find.byTooltip('發票設定'));
      expect(tester.widget<TextField>(tokenField()).enabled, isFalse);
    });

    testWidgets('連線狀態讀不到時可以再試', (tester) async {
      server.stuck['GET /api/invoices/settings'] = (500, {'error': 'x'});
      await open(tester);
      await wait(tester);
      expect(has('讀不到發票存摺的連線狀態'), findsOneWidget);
      server.stuck.clear();
      await press(tester, '再試一次');
      expect(find.widgetWithText(TextButton, '更新發票'), findsOneWidget);
    });
  });

  group('清單', () {
    void many(int count) => server.slips = [
      for (var i = 1; i <= count; i++)
        Slip(
          'm$i',
          DateTime.utc(
            2026,
            12,
            24,
          ).subtract(Duration(days: i)).toIso8601String().substring(0, 10),
          1000 + i,
          '店家$i',
          number: 'CD${10000000 + i}',
        ),
    ];

    testWidgets('三百張：數量是全部的，先列五十張，用搜尋找得到最舊的', (tester) async {
      many(300);
      await open(tester);
      expect(has('300 張發票待確認'), findsOneWidget);
      expect(find.text('已顯示 50 張，共 300 張'), findsOneWidget);
      await press(tester, '再看 50 張');
      expect(find.text('已顯示 100 張，共 300 張'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '1,300');
      await settle(tester);
      expect(find.text('找到 1 張'), findsOneWidget);
      expect(find.text('店家300'), findsOneWidget);
    });

    testWidgets('已綁定的只先讀一頁，選了期別才往前讀到那一期', (tester) async {
      many(300);
      for (final slip in server.slips) {
        slip.linked = 'milk';
      }
      await open(tester);
      await press(tester, find.text('已綁定 300').last);
      Iterable<String> pages() => [
        for (final request in server.to('GET /api/invoices'))
          if (request.url.queryParameters['bindingStatus'] == 'linked')
            request.url.queryParameters['page']!,
      ];
      expect(pages(), ['1']);
      await press(tester, '所有期別');
      await press(tester, '115 年 5–6 月');
      expect(pages(), ['1', '2', '3']);
      expect(find.text('找到 61 張'), findsOneWidget);
      expect(find.text('店家177'), findsOneWidget);
    });

    testWidgets('找不到時可以清掉條件', (tester) async {
      await open(tester);
      await tester.enterText(find.byType(TextField).first, '沒有這家');
      await settle(tester);
      expect(find.text('沒有符合的發票'), findsOneWidget);
      await press(tester, '清除搜尋與期別');
      expect(find.text('轉角咖啡'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        '',
      );
    });

    testWidgets('讀不到時可以再試；讀過的留著並說是舊的', (tester) async {
      server.down = true;
      await open(tester);
      await wait(tester);
      expect(find.text('再試一次'), findsOneWidget);
      server.down = false;
      await press(tester, '再試一次');
      expect(find.text('轉角咖啡'), findsOneWidget);

      server.stuck['GET /api/invoices'] = (500, {'error': 'x'});
      // 往下拉多遠才會更新，看畫面有多高。
      tester.view.physicalSize = const Size(400, 900);
      await settle(tester);
      await tester.fling(find.text('轉角咖啡'), const Offset(0, 600), 1500);
      await wait(tester);
      await wait(tester);
      expect(has('下面是之前讀到的內容'), findsOneWidget);
      expect(find.text('轉角咖啡'), findsOneWidget);
    });

    testWidgets('發票在別的裝置刪掉了', (tester) async {
      await open(tester);
      server.slips.removeWhere((slip) => slip.id == 'coffee');
      await press(tester, '轉角咖啡');
      expect(find.text('這張發票已經不在了'), findsOneWidget);
    });
  });
}
