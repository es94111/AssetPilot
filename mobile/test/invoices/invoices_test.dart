// 發票頁：一張一張確認、改綁、解除、不處理、復原、分攤。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/ledger_changes.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/screens/invoices/invoices_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'invoices_fixture.dart';

const _market = 'PATCH /api/invoices/market';

void main() {
  late InvoicesServer server;
  setUp(() async {
    server = InvoicesServer();
    await server.install();
  });

  Future<void> open(WidgetTester tester, {Size? size}) => openPage(
    tester,
    const InvoicesScreen(),
    size: size ?? const Size(400, 3000),
  );

  /// 提示要先收掉，下一個才看得到。
  Future<void> hush(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 12));
    await settle(tester);
  }

  /// 不確定有沒有存好時，會等一下再問伺服器。
  Future<void> wait(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
  }

  testWidgets('最像的一筆先提出理由，綁好接著看下一張，可以復原', (tester) async {
    await open(tester);
    expect(has('3 張發票待確認'), findsOneWidget);
    expect(has('另外 1 張放在「不處理」'), findsOneWidget);
    expect(find.text('待確認 3'), findsWidgets);
    expect(find.text('全部 5'), findsWidgets);

    await press(tester, '開始確認');
    expect(has('第 1 張，共 3 張待確認'), findsOneWidget);
    expect(find.text('最可能是這一筆'), findsOneWidget);
    expect(find.text('同一天、金額一樣、店名相同'), findsOneWidget);
    expect(find.text('早 2 天記帳、金額一樣'), findsOneWidget);
    expect(find.text('同一天、少 6，可能用了折抵'), findsOneWidget);

    await press(tester, find.text('綁到這一筆').first);
    expect(server.slip('market').linked, 'milk');
    expect(server.sent(_market), [
      {'transactionId': 'milk'},
    ]);
    expect(has('第 1 張，共 2 張待確認'), findsOneWidget);
    expect(find.text('便利小站'), findsWidgets);
    expect(has('好鄰居超市股份有限公司的發票已綁到 12/23'), findsOneWidget);

    await press(tester, '復原');
    expect(server.slip('market').linked, isNull);
    expect(has('回到待確認'), findsOneWidget);
  });

  testWidgets('沒有像的支出：用日期找一筆來綁', (tester) async {
    await open(tester);
    await press(tester, '轉角咖啡');
    expect(has('前 3 天到後 7 天都沒有像的支出'), findsOneWidget);
    await press(tester, '用日期找別的支出');
    expect(find.text('這天沒有可綁定的支出'), findsOneWidget);
    server.expenses.add(tx('cup', '2026-12-22', 100, 'drink', 'cash', '拿鐵'));
    await press(tester, '12/22');
    await tester.tap(find.text('完成').last);
    await settle(tester);
    expect(find.text('拿鐵'), findsOneWidget);
    await press(tester, '綁定');
    expect(server.slip('coffee').linked, 'cup');
  });

  testWidgets('已綁定的可以改綁、解除，兩種都能復原', (tester) async {
    server.expenses.add(
      tx('noodle', '2026-10-21', 390, 'dinner', 'cash', '麵店'),
    );
    await open(tester);
    await press(tester, find.text('已綁定 1').last);
    await press(tester, '和風拉麵');
    expect(find.text('綁到這筆支出'), findsOneWidget);

    await press(tester, '改綁別筆');
    expect(find.text('麵店'), findsOneWidget);
    await press(tester, find.text('綁到這一筆').first);
    expect(server.slip('ramen').linked, 'noodle');
    expect(find.text('麵店'), findsOneWidget);
    await press(tester, '復原');
    expect(server.slip('ramen').linked, 'dinner');
    await hush(tester);

    await press(tester, '解除綁定');
    expect(server.slip('ramen').linked, isNull);
    expect(server.expense('dinner'), isNotNull);
    expect(has('已解除綁定，支出還在'), findsOneWidget);
    await press(tester, '復原');
    expect(server.slip('ramen').linked, 'dinner');
  });

  testWidgets('不處理的可以復原，也可以從「不處理」放回來', (tester) async {
    await open(tester);
    await press(tester, '便利小站');
    // 首頁聽到這個通知就重讀「N 張發票待確認」。
    var told = ledgerRevision.value;
    await press(tester, find.widgetWithText(TextButton, '不處理'));
    expect(server.slip('store').ignored, isTrue);
    expect(ledgerRevision.value, greaterThan(told));
    told = ledgerRevision.value;
    await press(tester, '復原');
    expect(server.slip('store').ignored, isFalse);
    expect(ledgerRevision.value, greaterThan(told));
    await hush(tester);
    await press(tester, find.byTooltip('返回').last);

    await press(tester, find.text('不處理 1').last);
    await press(tester, '停車場');
    expect(find.textContaining('你選了不處理'), findsWidgets);
    await press(tester, '放回待確認');
    expect(server.slip('park').ignored, isFalse);
    expect(find.text('停車場的發票放回待確認了'), findsOneWidget);
    // 放回來之後直接接著確認。
    expect(find.text('是哪一筆支出？'), findsOneWidget);
    await press(tester, find.byTooltip('返回').last);
    expect(has('4 張發票待確認'), findsOneWidget);
  });

  testWidgets('最後一張處理完就回到清單', (tester) async {
    server.slips = [server.slip('coffee')];
    await open(tester);
    await press(tester, '開始確認');
    await press(tester, find.widgetWithText(TextButton, '不處理'));
    expect(find.text('是哪一筆支出？'), findsNothing);
    expect(find.text('發票都對好了'), findsOneWidget);
    expect(find.text('都確認完了'), findsOneWidget);
  });

  group('沒收到回應', () {
    testWidgets('查證後其實有綁好，照成功處理', (tester) async {
      await open(tester);
      await press(tester, '開始確認');
      server.lost.add(_market);
      await press(tester, find.text('綁到這一筆').first);
      await wait(tester);
      expect(has('發票已綁到 12/23'), findsOneWidget);
      expect(server.to(_market), hasLength(1));
    });

    testWidgets('查證後沒有存到，說清楚沒有存', (tester) async {
      await open(tester);
      await press(tester, '開始確認');
      server.cut.add(_market);
      await press(tester, find.text('綁到這一筆').first);
      await wait(tester);
      expect(has('剛才那次沒有存進去'), findsOneWidget);
      expect(server.slip('market').linked, isNull);
    });

    testWidgets('連查證都失敗才說不確定', (tester) async {
      await open(tester);
      await press(tester, '開始確認');
      server.down = true;
      await press(tester, find.text('綁到這一筆').first);
      await wait(tester);
      await wait(tester);
      expect(has('沒收到回應，不確定有沒有存好'), findsOneWidget);
    });
  });

  testWidgets('那筆支出剛被別張發票綁走：說原因並重讀', (tester) async {
    await open(tester);
    await press(tester, '開始確認');
    server.slip('store').linked = 'milk';
    await press(tester, find.text('綁到這一筆').first);
    expect(has('這筆支出已綁定另一張發票'), findsOneWidget);
    expect(server.slip('market').linked, isNull);
  });

  testWidgets('沒有網路時不送出', (tester) async {
    await open(tester);
    await press(tester, '開始確認');
    ConnectivityService.instance.isOnline.value = false;
    await press(tester, find.text('綁到這一筆').first);
    expect(has('還沒有送出'), findsOneWidget);
    expect(server.writes, isEmpty);
  });

  group('付款與品項分類', () {
    /// 第 [index] 個品項的實付。
    Future<void> fill(WidgetTester tester, int index, String text) async {
      await tester.enterText(
        find.descendant(
          of: find.byKey(ValueKey('ramen-$index')),
          matching: find.byType(TextField),
        ),
        text,
      );
      await tester.pump();
    }

    Future<void> linked(WidgetTester tester) async {
      await open(tester);
      await press(tester, find.text('已綁定 1').last);
      await press(tester, '和風拉麵');
      await press(tester, '付款與品項分類');
    }

    testWidgets('自己填：加起來要等於實付才能存', (tester) async {
      await linked(tester);
      expect(enabled(tester, '存好修改'), isFalse);
      await press(tester, '自己填');
      await fill(tester, 0, '250');
      await fill(tester, 1, '90');
      await press(tester, '存好修改');
      expect(has('加起來要等於實際付的錢'), findsOneWidget);
      expect(server.writes, isEmpty);
      await fill(tester, 1, '140');
      await press(tester, '存好修改');
      expect(server.slip('ramen').manual, [250, 140]);
      expect(find.text('付款與品項分類已存好'), findsOneWidget);
      expect(enabled(tester, '存好修改'), isFalse);
    });

    testWidgets('小數、沒填都不能存', (tester) async {
      await linked(tester);
      await press(tester, '自己填');
      for (final text in ['', '89.5', '-1']) {
        await fill(tester, 1, text);
        await press(tester, '存好修改');
        expect(has('每個品項都要填整數金額'), findsOneWidget, reason: text);
      }
      await fill(tester, 1, '90');
      await type(tester, '禮券折抵（選填）', '1.5');
      await press(tester, '存好修改');
      expect(find.text('禮券折抵請填整數金額'), findsOneWidget);
      expect(server.writes, isEmpty);
    });

    testWidgets('支出改過金額後要重新確認：內容沒有改也能存', (tester) async {
      server.slip('ramen').repriced = true;
      await linked(tester);
      expect(has('請確認各品項實付'), findsOneWidget);
      await press(tester, '存好修改');
      expect(server.slip('ramen').repriced, isFalse);
      expect(has('請確認各品項實付'), findsNothing);
      expect(enabled(tester, '存好修改'), isFalse);
    });

    testWidgets('品項分類可以選父分類', (tester) async {
      await linked(tester);
      await press(tester, find.text('和交易相同').first);
      await press(tester, find.text('點心').last);
      await press(tester, '存好修改');
      expect(server.slip('ramen').categories, ['snack', null]);
      expect(server.slip('ramen').manual, [null, null]);
    });

    testWidgets('整張用禮券付清，不用綁定', (tester) async {
      await open(tester);
      await press(tester, '開始確認');
      await press(tester, '付款與品項分類');
      await press(tester, '整張都用禮券付清');
      await press(tester, '存好修改');
      final slip = server.slip('market');
      expect((slip.covered, slip.voucher), (true, 486));
      expect(find.textContaining('沒有實際付錢，所以不用綁定支出'), findsOneWidget);
      expect(find.text('是哪一筆支出？'), findsNothing);
      await press(tester, '整張都用禮券付清');
      await type(tester, '禮券折抵（選填）', '');
      await press(tester, '存好修改');
      expect((slip.covered, slip.voucher), (false, null));
      expect(find.text('是哪一筆支出？'), findsOneWidget);
    });

    testWidgets('伺服器說品項變了：填的留著，說明原因', (tester) async {
      await linked(tester);
      await type(tester, '禮券折抵（選填）', '20');
      server.refused['PATCH /api/invoices/ramen'] = (
        409,
        {'error': '品項明細已變更，請重新開啟發票', 'code': 'InvoiceItemsChanged'},
      );
      await press(tester, '存好修改');
      expect(has('品項明細已變更'), findsOneWidget);
      expect(find.text('20'), findsOneWidget);
    });
  });

  testWidgets('隱藏金額時，清單、理由和提示都看不到數字', (tester) async {
    await open(tester);
    await setAmountsHidden(true);
    await settle(tester);
    expect(has('486'), findsNothing);
    await press(tester, '開始確認');
    await press(tester, find.text('綁到這一筆').first);
    expect(has('的發票已綁到'), findsOneWidget);
    for (final number in ['486', '480', '少 6']) {
      expect(has(number), findsNothing, reason: number);
    }
  });

  testWidgets('平板並排：選了在右邊看，關掉回到清單；變窄時內容不會不見', (tester) async {
    await open(tester, size: const Size(1000, 1800));
    await press(tester, '開始確認');
    expect(find.text('是哪一筆支出？'), findsOneWidget);
    expect(find.text('待確認 3').hitTestable(), findsWidgets);
    await press(tester, '記成新的一筆');
    await type(tester, '備註（選填）', '寫到一半');
    tester.view.physicalSize = const Size(400, 1800);
    await settle(tester);
    expect(find.text('寫到一半'), findsOneWidget);
    expect(find.text('待確認 3').hitTestable(), findsNothing);
    tester.view.physicalSize = const Size(1000, 1800);
    await settle(tester);
    expect(find.text('寫到一半'), findsOneWidget);
    await press(tester, find.byTooltip('關閉發票明細'));
    expect(find.text('寫到一半'), findsNothing);
    expect(find.text('開始確認'), findsOneWidget);
  });

  testWidgets('手機整頁的明細，轉成橫的也留著', (tester) async {
    await open(tester);
    await press(tester, '開始確認');
    await press(tester, '記成新的一筆');
    await type(tester, '備註（選填）', '寫到一半');
    tester.view.physicalSize = const Size(900, 1800);
    await settle(tester);
    expect(find.text('寫到一半'), findsOneWidget);
    await press(tester, find.byTooltip('返回').last);
    expect(find.text('開始確認'), findsOneWidget);
  });

  testWidgets('明細開著時，底下的發票頁被收掉：明細一起關', (tester) async {
    await open(tester);
    await press(tester, '開始確認');
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    final page = ModalRoute.of(
      tester.element(find.byType(InvoicesScreen, skipOffstage: false)),
    )!;
    navigator.replaceRouteBelow(
      anchorRoute: ModalRoute.of(tester.element(find.text('是哪一筆支出？')))!,
      newRoute: MaterialPageRoute<void>(builder: (_) => const Text('首頁')),
    );
    await settle(tester);
    expect(page.isActive, isFalse);
    expect(tester.takeException(), isNull);
    expect(find.text('是哪一筆支出？'), findsNothing);
    expect(find.text('首頁'), findsOneWidget);
  });

  testWidgets('換到共用帳本：說明只在個人帳本，可以切回來', (tester) async {
    await open(tester);
    await press(tester, '開始確認');
    await ApiClient.instance.setActiveLedgerId('home');
    await settle(tester);
    expect(find.text('發票只在個人帳本'), findsOneWidget);
    expect(find.text('是哪一筆支出？'), findsNothing);
    server.requests.clear();
    await press(tester, '切換到個人帳本');
    expect(ApiClient.instance.activeLedgerId, personalLedger);
    expect(has('3 張發票待確認'), findsOneWidget);
  });
}
