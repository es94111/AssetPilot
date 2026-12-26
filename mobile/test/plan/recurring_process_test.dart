// 固定收支的「現在補記」：補了幾筆、補不了、不確定、換帳本、檢視者。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/ledger_changes.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/screens/plan/plan_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'fixture.dart';

const _path = '/api/recurring/process', _step = 'POST $_path';

void main() {
  late PlanServer server;

  setUp(() async {
    server = PlanServer()..start();
    server.rules.addAll(missedRules());
    await ApiClient.instance.setActiveLedgerId('personal:test');
  });

  Future<void> open(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(400, 2600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: const PlanScreen(tab: PlanTab.recurring),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder label(String key, [Json vars = const {}]) =>
      find.text(trKey(key, vars));
  Finder says(String text) => find.textContaining(text, findRichText: true);
  final button = find.byKey(const ValueKey('recurring-catch-up'));

  /// 送出、重讀都做完。讀不到時會隔幾秒再試一次。
  Future<void> finish(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 500));
      if (find.byType(SnackBar).evaluate().isNotEmpty) break;
    }
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// 按了以後圈圈會一直轉，所以不等畫面靜止。
  Future<void> press(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.tap(target);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// 提示和重讀的計時器都跑完。
  Future<void> settle(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 12));

  Finder trouble(int count) => label('uiRecurringTrouble', {'count': count});
  int sent() => server.to(_path, 'POST').length;

  testWidgets('漏記的說從哪一期開始，補記後說幾筆、清單跟著更新', (tester) async {
    await open(tester);
    expect(trouble(3), findsOneWidget);
    expect(says('從 11 月 20 日起有 2 期還沒記。'), findsOneWidget);
    expect(says('12 月 22 日這一期還沒記。'), findsOneWidget);
    final before = ledgerChanges.value;
    await press(tester, button);
    expect(sent(), 1);
    expect(server.to(_path, 'POST').single.body, isEmpty);
    expect(label('uiRecurringCaughtUp', {'count': 3}), findsOneWidget);
    // 停住的那一筆還在，但沒有能補的了。
    expect(trouble(1), findsOneWidget);
    expect(button, findsNothing);
    expect(says('還沒記'), findsNothing);
    // 首頁、交易、帳戶、預算都聽這個重讀。
    expect(ledgerChanges.value, greaterThan(before));
    await settle(tester);
  });

  testWidgets('補記後，看過的預算頁也重讀', (tester) async {
    await open(tester);
    Finder tab(PlanTab tab) => find
        .descendant(
          of: find.byType(ApTabs),
          matching: find.text(trKey(tab.label)),
        )
        .last;
    await press(tester, tab(PlanTab.budget));
    await press(tester, tab(PlanTab.recurring));
    final before = server.to('/api/budgets').length;
    expect(before, greaterThan(0));
    await press(tester, button);
    await settle(tester);
    expect(server.to('/api/budgets').length, greaterThan(before));
  });

  testWidgets('伺服器先自動補好才回 0 筆時，仍說實際補了幾筆', (tester) async {
    server.postsFirst = true;
    await open(tester);
    await press(tester, button);
    expect(label('uiRecurringCaughtUp', {'count': 3}), findsOneWidget);
    expect(label('uiRecurringNothing'), findsNothing);
    await settle(tester);
  });

  testWidgets('打開以後都處理掉了，說沒有需要補記的', (tester) async {
    await open(tester);
    server.rules.removeWhere((r) => '${r['id']}'.startsWith('m'));
    await press(tester, button);
    expect(label('uiRecurringNothing'), findsOneWidget);
    await settle(tester);
  });

  testWidgets('金額或匯率不對的補不了，說還剩幾筆', (tester) async {
    server.unpostable.add('m2');
    await open(tester);
    await press(tester, button);
    final left = trKey('uiAppPlanCatchUpLeft', {'count': 1});
    expect(says('補記了 2 筆。$left'), findsOneWidget);
    expect(trouble(2), findsOneWidget);
    await press(tester, button);
    expect(find.text(left), findsOneWidget);
    expect(label('uiRecurringNothing'), findsNothing);
    await settle(tester);
  });

  final unclear = <String, void Function()>{
    '沒收到回應': () => server.lost.add(_step),
    '504': () => server.garbled[_step] = reply({'error': 'timeout'}, 504),
    '回的是網頁': () => server.garbled[_step] = http.Response(
      '<html></html>',
      200,
      headers: {'content-type': 'text/html'},
    ),
    '沒有說幾筆': () => server.garbled[_step] = reply({'ok': true}),
  };
  for (final MapEntry(:key, :value) in unclear.entries) {
    testWidgets('$key：不說補好了，重讀清單', (tester) async {
      value();
      await open(tester);
      final reads = server.to('/api/recurring').length;
      await press(tester, button);
      expect(label('uiAppPlanCatchUpUnsure'), findsOneWidget);
      expect(says('補記了'), findsNothing);
      expect(server.to('/api/recurring').length, greaterThan(reads));
      // 伺服器其實補好了，清單看得出來。
      expect(button, findsNothing);
      await settle(tester);
    });
  }

  testWidgets('不確定而且還沒記的，可以再按一次', (tester) async {
    server.refused[_step] = (500, {'error': '產生流程失敗'});
    await open(tester);
    await press(tester, button);
    expect(label('uiAppPlanCatchUpUnsure'), findsOneWidget);
    await press(tester, button);
    expect(label('uiRecurringCaughtUp', {'count': 3}), findsOneWidget);
    await settle(tester);
  });

  testWidgets('補記後就斷線，讀不到清單時照伺服器說的筆數', (tester) async {
    server.dropAfter = _step;
    await open(tester);
    await press(tester, button);
    await finish(tester);
    expect(label('uiRecurringCaughtUp', {'count': 3}), findsOneWidget);
    await settle(tester);
  });

  testWidgets('伺服器拒絕時說原因', (tester) async {
    server.refused[_step] = (403, {'error': '你只能查看這本帳'});
    await open(tester);
    await press(tester, button);
    expect(says('你只能查看這本帳'), findsOneWidget);
    expect(label('uiAppPlanCatchUpUnsure'), findsNothing);
    await settle(tester);
  });

  testWidgets('沒有網路時說還沒送出', (tester) async {
    await open(tester);
    server.down = true;
    ConnectivityService.instance.isOnline.value = false;
    await press(tester, button);
    await finish(tester);
    expect(label('uiAppPlanNotSent'), findsOneWidget);
    expect(trouble(3), findsOneWidget);
    await settle(tester);
  });

  testWidgets('帳本正在匯入時一直等，按鈕鎖住，只送一次', (tester) async {
    final hold = server.holds[_step] = Completer();
    await open(tester);
    await press(tester, button);
    expect(tester.widget<ApButton>(button).busy, isTrue);
    await tester.tap(button, warnIfMissed: false);
    await press(tester, find.byKey(const ValueKey('recurring-m1')));
    final busy = tester
        .widgetList<ApButton>(find.byType(ApButton))
        .where((b) => b.label == trKey('uiRecurringCatchUp') && b.busy);
    expect(busy.length, 2); // 清單上的和明細裡的
    await press(tester, find.byTooltip(trKey('commonClose')));
    hold.complete();
    await finish(tester);
    expect(sent(), 1);
    expect(label('uiRecurringCaughtUp', {'count': 3}), findsOneWidget);
    await settle(tester);
  });

  testWidgets('中途換帳本：補到原本那本，不在別本帳上說結果', (tester) async {
    final hold = server.holds[_step] = Completer();
    await open(tester);
    await press(tester, button);
    await ApiClient.instance.setActiveLedgerId('other');
    hold.complete();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      server.to(_path, 'POST').single.headers.values,
      contains('personal:test'),
    );
    expect(says('補記了'), findsNothing);
    await settle(tester);
  });

  testWidgets('換了帳本還沒讀好時，不能補上一本的', (tester) async {
    await open(tester);
    server.broken.add('/api/recurring');
    await ApiClient.instance.setActiveLedgerId('other');
    await settle(tester);
    expect(button, findsNothing);
  });

  testWidgets('明細說漏了幾期，按「現在補記」', (tester) async {
    await open(tester);
    await press(tester, find.byKey(const ValueKey('recurring-m1')));
    expect(says('從 11 月 20 日起有 2 期還沒記。'), findsNWidgets(2));
    expect(label('uiAppPlanNextThree'), findsNothing);
    expect(label('commonEdit'), findsOneWidget);
    await press(tester, label('uiRecurringCatchUp').last);
    expect(sent(), 1);
    expect(label('uiRecurringCaughtUp', {'count': 3}), findsOneWidget);
    await settle(tester);
  });

  testWidgets('檢視者看得到漏記，但沒有按鈕', (tester) async {
    await ApiClient.instance.setActiveLedgerId('family', readOnly: true);
    await open(tester);
    expect(says('從 11 月 20 日起有 2 期還沒記。'), findsOneWidget);
    expect(label('uiRecurringCatchUp'), findsNothing);
    await press(tester, find.byKey(const ValueKey('recurring-m1')));
    expect(label('uiRecurringCatchUp'), findsNothing);
    await settle(tester);
  });
}
