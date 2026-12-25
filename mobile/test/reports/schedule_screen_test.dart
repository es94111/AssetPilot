// 定期寄送：誰看得到、什麼時候寄、上次有沒有寄成、開關、新增、修改、刪除、測試信。
import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/report_schedule_screen.dart';
import 'package:assetpilot/screens/reports/schedule_words.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'schedule_fixture.dart';

const _path = '/api/user/report-schedules';

void main() {
  late ScheduleServer server;

  setUp(() async {
    server = ScheduleServer()..start();
    await ApiClient.instance.setActiveLedgerId(personalLedger);
  });

  Future<void> open(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(400, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: const ReportScheduleScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Finder inCard(String id, Finder finder) => find.descendant(
    of: find.byKey(ValueKey('schedule-$id')),
    matching: finder,
  );
  Finder toggle(String id) => inCard(id, find.byType(Switch));
  bool isOn(WidgetTester tester, String id) =>
      tester.widget<Switch>(toggle(id)).value;
  List<Json> sent(String method) => [
    for (final request in server.requests)
      if (request.method == method && request.url.path.startsWith(_path))
        jsonDecode(request.body) as Json,
  ];

  test('什麼時候寄', () {
    String when(Json row) => sendWhen(ReportSchedule.fromJson(row));
    expect(when(schedule('a', freq: 'daily', hour: 7, minute: 5)), '每天 07:05');
    expect(when(schedule('a', freq: 'weekly', weekday: 0)), '每週日 09:00');
    expect(when(schedule('a', freq: 'weekly', weekday: 6)), '每週六 09:00');
    expect(when(schedule('a', dayOfMonth: 28)), '每月 28 日 09:00');
    expect(when(schedule('a', dayOfMonth: 0)), '每月最後一天 09:00');
  });

  test('上次沒寄成的原因，不露出給管理員看的細節', () {
    String? problem(String summary) => sendProblem(
      ReportSchedule.fromJson(
        schedule('a', lastSummary: summary, lastRun: DateTime.utc(2026)),
      ),
    );
    const at = '2026-12-01T01:03:05.000Z 排程：';
    expect(problem(''), null);
    expect(problem('${at}Email 成功(resend)（完成於 2026）'), null);
    expect(problem('$at寄送中'), null);
    expect(problem('$at本月份已寄送過（dedup skip）'), null);
    expect(problem('${at}Email 失敗：信箱滿了'), '信箱滿了');
    expect(problem('$at寄信服務未設定（請設定 A 環境變數）'), '寄信服務未設定');
    expect(problem('$at此帳本為唯讀，檢視者不接收寄送'), '此帳本為唯讀，檢視者不接收寄送');
  });

  testWidgets('說清楚寄給誰、誰看得到、什麼時候才會寄', (tester) async {
    await open(tester);
    expect(find.text('寄到 demo@example.com'), findsOneWidget);
    expect(find.textContaining('只有你和網站管理員看得到'), findsOneWidget);
    expect(find.textContaining('時間到了就會寄出'), findsOneWidget);
    expect(find.textContaining('可以請網站管理員寄'), findsOneWidget);
    expect(find.text('寄一封測試信'), findsNothing);
    expect(inCard('rs_1', find.text('每月 1 日 09:00')), findsOneWidget);
    expect(inCard('rs_1', find.textContaining('上次寄出')), findsOneWidget);
    expect(inCard('rs_2', find.text('我們家')), findsOneWidget);
    // 沒寄成也會記時間，不能說成「上次寄出」。
    expect(inCard('rs_2', find.textContaining('上次寄出')), findsNothing);
    expect(inCard('rs_2', find.text('上次沒有寄成：寄信服務未設定')), findsOneWidget);
    expect(inCard('rs_3', find.text('還沒寄過')), findsOneWidget);
    expect(
      [
        for (final id in const ['rs_1', 'rs_2', 'rs_3']) isOn(tester, id),
      ],
      [true, true, false],
    );
  });

  testWidgets('讀不到自己的資料時，清單還是能用', (tester) async {
    server.broken.add('/api/auth/me');
    await open(tester);
    expect(find.text('寄到你登入用的信箱'), findsOneWidget);
    expect(find.text('每月 1 日 09:00'), findsOneWidget);
  });

  testWidgets('開關：關掉、打開都說結果', (tester) async {
    await open(tester);
    await tap(tester, toggle('rs_1'));
    expect(sent('PUT').last, {'enabled': false});
    expect(isOn(tester, 'rs_1'), false);
    expect(find.text('關掉了，不會再寄'), findsOneWidget);
    await tap(tester, toggle('rs_3'));
    expect(sent('PUT').last, {'enabled': true, 'notifyEmail': true});
    expect(isOn(tester, 'rs_3'), true);
  });

  testWidgets('開關沒收到回應：有改到就當成功，沒改到就退回並說明', (tester) async {
    await open(tester);
    server.lost.add('PUT $_path/rs_1');
    await tap(tester, toggle('rs_1'));
    expect(isOn(tester, 'rs_1'), false);
    expect(find.text('關掉了，不會再寄'), findsOneWidget);
    server.refused['PUT $_path/rs_2'] = (500, {'error': '伺服器錯誤'});
    await tap(tester, toggle('rs_2'));
    expect(isOn(tester, 'rs_2'), true);
    expect(find.text('沒有改成功，再試一次'), findsOneWidget);
  });

  testWidgets('還沒有任何寄送：選每週，直接存', (tester) async {
    server.schedules = [];
    await open(tester);
    expect(find.text('還沒有定期寄送'), findsOneWidget);
    await tap(tester, find.text('每週'));
    expect(find.text('週一'), findsOneWidget);
    await tap(tester, find.text('存好'));
    expect(sent('POST').single, {
      'ledgerId': personalLedger,
      'freq': 'weekly',
      'hour': 9,
      'minute': 0,
      'weekday': 1,
      'dayOfMonth': 1,
      'enabled': true,
      'notifyEmail': true,
    });
    expect(find.text('存好了，每週一 09:00 寄出'), findsOneWidget);
    expect(find.text('每週一 09:00'), findsOneWidget);
  });

  testWidgets('新增時沒收到回應，不會存兩份', (tester) async {
    server.schedules = [];
    await open(tester);
    await tap(tester, find.text('每日'));
    server.lost.add('POST $_path');
    await tap(tester, find.text('存好'));
    expect(server.schedules, hasLength(1));
    expect(find.text('每天 09:00'), findsOneWidget);
  });

  testWidgets('修改：換帳本、日期、停用，只能查看的帳本不能選', (tester) async {
    await open(tester);
    await tap(tester, inCard('rs_1', find.text('修改')));
    await tap(tester, find.text('1 號'));
    await tester.scrollUntilVisible(
      find.text('每月最後一天'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tap(tester, find.text('每月最後一天'));
    await tap(tester, find.byIcon(ApIcons.chevronDown).last);
    expect(find.text('登山社'), findsNothing);
    await tap(tester, find.text('我們家').last);
    await tap(tester, find.byType(Switch).last);
    await tap(tester, find.text('存好修改'));
    expect(sent('PUT').single, {
      'ledgerId': 'home',
      'freq': 'monthly',
      'hour': 9,
      'minute': 0,
      'weekday': 1,
      'dayOfMonth': 0,
      'enabled': false,
      'notifyEmail': true,
    });
    expect(find.text('存好了，目前不會寄'), findsOneWidget);
  });

  testWidgets('時間用系統的時鐘選', (tester) async {
    await open(tester);
    await tap(tester, inCard('rs_1', find.text('修改')));
    await tap(tester, find.text('09:00'));
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tap(tester, find.text('完成'));
    expect(find.byType(TimePickerDialog), findsNothing);
    expect(find.text('09:00'), findsOneWidget);
  });

  testWidgets('原本的帳本變成只能查看：要換一本才能存', (tester) async {
    server.schedules = [schedule('rs_9', ledgerId: 'club')];
    await open(tester);
    await tap(tester, inCard('rs_9', find.text('修改')));
    expect(find.textContaining('選另一本才能寄'), findsOneWidget);
    await tap(tester, find.text('存好修改'));
    expect(sent('PUT'), isEmpty);
  });

  testWidgets('別的裝置剛改過：先看兩邊的差別；剛寄出一次不算改過', (tester) async {
    await open(tester);
    await tap(tester, inCard('rs_1', find.text('修改')));
    server.schedules[0] = {...server.schedules[0], 'hour': 10};
    await tap(tester, find.text('存好修改'));
    expect(sent('PUT'), isEmpty);
    expect(find.text('每月 1 日 10:00'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await open(tester);
    await tap(tester, inCard('rs_1', find.text('修改')));
    server.schedules[0] = {
      ...server.schedules[0],
      'lastRun': 5000,
      'updatedAt': 5000,
    };
    await tap(tester, find.text('存好修改'));
    expect(sent('PUT'), hasLength(1));
  });

  testWidgets('刪除前先確認', (tester) async {
    await open(tester);
    await tap(tester, inCard('rs_1', find.text('修改')));
    await tap(tester, find.byTooltip('刪除'));
    expect(find.text('刪除「每月 1 日 09:00」的寄送？'), findsOneWidget);
    await tap(tester, find.text('刪除').last);
    expect(server.schedules, hasLength(2));
    expect(find.text('刪除了，不會再寄'), findsOneWidget);
  });

  group('測試信', () {
    testWidgets('只能查看的管理員不能寄', (tester) async {
      server.viewerAdmin = true;
      await open(tester);
      expect(find.text('寄一封測試信'), findsNothing);
      expect(find.textContaining('可以請網站管理員寄'), findsOneWidget);
    });
    Future<void> send(WidgetTester tester) async {
      server.admin = true;
      await open(tester);
      // 停用中的不會寄，所以沒有這個按鈕。
      expect(find.text('寄一封測試信'), findsNWidgets(2));
      await tap(tester, inCard('rs_1', find.text('寄一封測試信')));
      expect(find.text('現在寄一封到 demo@example.com？'), findsOneWidget);
      expect(find.textContaining('這個月不會再寄'), findsOneWidget);
      await tap(tester, find.text('寄出'));
    }

    testWidgets('寄出', (tester) async {
      await send(tester);
      expect(find.textContaining('寄出了。沒看到的話'), findsOneWidget);
    });
    testWidgets('這個月寄過了', (tester) async {
      server.test = (
        200,
        {
          'status': 'skipped',
          'sent': 0,
          'failed': 0,
          'skipped': 1,
          'channels': <String>[],
          'reason': '本月份已寄送過',
        },
      );
      await send(tester);
      expect(find.text('沒有寄出：本月份已寄送過'), findsOneWidget);
    });
    testWidgets('沒有寄信服務', (tester) async {
      server.test = (
        503,
        {'error': '寄信服務未設定（請設定 EMAIL_PROVIDER_PRIMARY 環境變數）'},
      );
      await send(tester);
      expect(find.text('沒有寄出：這個網站還沒有設定寄信服務'), findsOneWidget);
    });
    testWidgets('沒收到回應時不說寄出了，也不說沒寄', (tester) async {
      server.lost.add('POST /api/admin/report-schedules/rs_1/run-now');
      await send(tester);
      expect(find.textContaining('不確定有沒有寄出'), findsOneWidget);
    });
  });
}
