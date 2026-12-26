// 後台的報表寄送：清單、新增不會變兩份、暫停、馬上寄、刪除。
import 'dart:async';

import 'package:assetpilot/screens/admin/report_words.dart';
import 'package:assetpilot/screens/admin/reports_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../steps.dart';
import 'service_fixture.dart';

const _add = 'POST $schedulePath';
const _run = 'POST $schedulePath/rs_1/run-now';

void main() {
  late ServiceServer server;
  setUp(() async {
    server = ServiceServer()..beAdmin();
    await server.install();
  });

  Future<void> open(WidgetTester tester, {bool canWrite = true}) =>
      openPage(tester, ReportsSection(canWrite: canWrite));

  test('什麼時候寄、上次的結果', () {
    final rows = demoReports();
    expect(rows.map(reportWhen), [
      '每天 09:30',
      '每月最後一天 09:00',
      '每星期五 09:00',
      '每天 09:00',
    ]);
    expect(rows.map(reportState), ['啟用中', '啟用中', '已暫停', '要改用 Email']);
    expect(rows.map(reportFailed), [false, true, false, false]);
    expect(reportLast(rows[0]), '排程：Email 成功（resend）');
    expect(
      reportLast(rows[1]),
      '排程：Email 失敗\n錯誤：smtp: 535 authentication failed',
    );
    expect(reportLast(rows[2]), '還沒寄過');
    // 每天的不比星期與日期。
    expect(
      sameReport(report('a', weekday: 1), report('b', weekday: 3)),
      isTrue,
    );
    expect(
      sameReport(
        report('a', freq: 'weekly', weekday: 1),
        report('b', freq: 'weekly', weekday: 3),
      ),
      isFalse,
    );
  });

  testWidgets('清單說得出寄給誰、狀態與失敗；只能看的沒有按鈕', (tester) async {
    server.beAdmin(superAdmin: false);
    await open(tester, canWrite: false);
    expect(find.text('demo@example.com'), findsOneWidget);
    expect(find.text('上次沒有寄成功'), findsOneWidget);
    expect(find.text('已經刪除的使用者'), findsOneWidget);
    expect(find.byTooltip('新增報表寄送'), findsNothing);
    await press(tester, 'mei@example.com');
    expect(has('535 authentication failed'), findsOneWidget);
    expect(has('月報一個月只會寄一次'), findsOneWidget);
    for (final word in ['馬上寄', '暫停', '恢復', '刪除']) {
      expect(find.text(word), findsNothing);
    }
  });

  testWidgets('新增：每週星期五，內容送對；已經有一樣的不讓存', (tester) async {
    await open(tester);
    await press(tester, find.byTooltip('新增報表寄送'));
    await press(tester, 'demo@example.com');
    await press(tester, 'grandpa@example.com');
    await press(tester, '每週');
    await press(tester, '星期一');
    await press(tester, '星期五');
    expect(has('已經有一份一模一樣的（每星期五 09:00）'), findsOneWidget);
    await press(tester, '存好');
    expect(server.writes, isEmpty);
    await press(tester, find.text('星期五').last);
    await press(tester, '星期日');
    expect(find.text('每星期日 09:00 寄出。'), findsOneWidget);
    await press(tester, '存好');
    final sent = server.sent(_add).single;
    expect(sent.remove('clientRef'), matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(sent, {
      'userId': 'u3',
      'freq': 'weekly',
      'hour': 9,
      'minute': 0,
      'weekday': 0,
      'dayOfMonth': 1,
    });
    expect(find.text('已新增報表寄送'), findsOneWidget);
    expect(find.text('每星期日 09:00'), findsOneWidget);
  });

  testWidgets('新增沒收到回應：不說存好，再按也只有一份', (tester) async {
    server
      ..reports = []
      ..lost.add(_add);
    await open(tester);
    await press(tester, '新增報表寄送');
    server.broken.add('$schedulePath-later');
    await press(tester, '存好');
    expect(has('不確定有沒有做完'), findsOneWidget);
    expect(find.text('已新增報表寄送'), findsNothing);
    // 重讀以後看得到那一份，提醒不用再新增。
    expect(has('已經有一份一模一樣的'), findsOneWidget);
    await press(tester, '再試一次');
    expect(server.reports, hasLength(1));

    // 改了內容再送：先說剛才那一份其實存好了，再按才會加第二份。
    await press(tester, '每月');
    await press(tester, '再試一次');
    expect(has('剛才那一份（每天 09:00）其實已經新增好了'), findsOneWidget);
    expect(server.reports, hasLength(1));
    await press(tester, '再試一次');
    expect(server.reports, hasLength(2));
  });

  testWidgets('沒存進去時再送一次，識別碼相同', (tester) async {
    server.reports = [];
    await open(tester);
    await press(tester, '新增報表寄送');
    server.refused[_add] = (502, {'error': 'x'});
    await press(tester, '存好');
    expect(server.reports, isEmpty);
    await press(tester, '再試一次');
    expect(server.reports, hasLength(1));
    final refs = server.sent(_add).map((body) => body['clientRef']).toSet();
    expect(refs, hasLength(1));
  });

  testWidgets('暫停、恢復、改用 Email 都只送那一項', (tester) async {
    await open(tester);
    await press(tester, 'demo@example.com');
    await press(tester, '暫停');
    expect(server.sent('PUT $schedulePath/rs_1').single, {'enabled': false});
    expect(find.text('已暫停寄送'), findsOneWidget);
    expect(find.text('馬上寄'), findsNothing);
    await press(tester, '恢復');
    expect(server.sent('PUT $schedulePath/rs_1').last, {'enabled': true});
    // 分鐘不會因為伺服器的回應少了一欄就變成 0。
    expect(find.text('每天 09:30'), findsWidgets);
    await press(tester, find.byTooltip('關閉'));
    await press(tester, '已經刪除的使用者');
    // 沒寄過就只寫一次，不多一行空的日期。
    expect(find.text('還沒寄過'), findsOneWidget);
    expect(find.text('上次寄送'), findsNothing);
    await press(tester, '改用 Email');
    expect(server.sent('PUT $schedulePath/rs_4').single, {'notifyEmail': true});
  });

  testWidgets('暫停沒收到回應、別處已經刪掉', (tester) async {
    await open(tester);
    await press(tester, 'demo@example.com');
    server.lost.add('PUT $schedulePath/rs_1');
    await press(tester, '暫停');
    expect(has('不確定有沒有做完'), findsOneWidget);
    expect(find.text('已暫停寄送'), findsNothing);
    // 重讀以後照真正的狀態。
    expect(find.text('恢復'), findsOneWidget);
    server.reports = [];
    await press(tester, '恢復');
    expect(find.text('這份排程已經不在了。'), findsOneWidget);
    expect(find.text('刪除'), findsNothing);
  });

  testWidgets('馬上寄：先確認收件人與內容，寄的時候不能重按', (tester) async {
    server.hold = Completer();
    await open(tester);
    await press(tester, 'demo@example.com');
    await press(tester, '馬上寄');
    expect(find.text('現在就寄一次？'), findsOneWidget);
    expect(has('寄前一天的收支'), findsOneWidget);
    expect(has('今天不會再自動寄'), findsOneWidget);
    expect(server.writes, isEmpty);
    await press(tester, '寄出');
    expect(has('正在寄'), findsOneWidget);
    expect(enabled(tester, '暫停'), isFalse);
    expect(enabled(tester, '刪除'), isFalse);
    // 關掉再打開，還是同一次。
    await press(tester, find.byTooltip('關閉'));
    await press(tester, 'mei@example.com');
    expect(enabled(tester, '馬上寄'), isFalse);
    await press(tester, find.byTooltip('關閉'));
    server.hold!.complete();
    await settle(tester);
    expect(find.text('已寄給 demo@example.com：Email 成功（resend）'), findsOneWidget);
    expect(server.to(_run), hasLength(1));
  });

  testWidgets('馬上寄的每一種結果', (tester) async {
    await open(tester);
    await press(tester, 'demo@example.com');
    Future<void> sendNow() async {
      await press(tester, '馬上寄');
      await press(tester, '寄出');
    }

    for (final (status, reason, text) in [
      ('failed', '535', '沒有寄成功：535'),
      ('already_running', '', '這一份正在寄，等一下再看結果。'),
      ('skipped', '本月份已寄送過', '這次沒有寄：本月份已寄送過'),
      ('disabled', '', '這份排程已經暫停。'),
    ]) {
      server.sendResult = {'status': status, 'reason': reason};
      await sendNow();
      expect(find.text(text), findsOneWidget, reason: status);
    }
    server.lost.add(_run);
    await sendNow();
    expect(has('不確定有沒有寄出'), findsOneWidget);
    server.garbled[_run] = http.Response('<html></html>', 504);
    await sendNow();
    expect(has('不確定有沒有寄出'), findsOneWidget);
    server.refused[_run] = (
      503,
      {
        'status': 'no_email_service',
        'error': '寄信服務未設定（請設定 EMAIL_PROVIDER_PRIMARY 環境變數）',
      },
    );
    await sendNow();
    expect(find.text('沒有寄出：這個網站還沒有設定寄信服務'), findsOneWidget);
  });

  testWidgets('沒有寄信服務時說寄不出去，也不給馬上寄', (tester) async {
    server.admin['email-providers'] = {'primary': '', 'fallback': ''};
    await open(tester);
    expect(find.text('還沒設定寄信服務，到時間也寄不出去。'), findsOneWidget);
    await press(tester, 'demo@example.com');
    expect(find.text('馬上寄'), findsNothing);
    expect(find.text('暫停'), findsOneWidget);
  });

  testWidgets('刪除：寫出是哪一份，沒收到回應不說刪好了，已經不在也算好了', (tester) async {
    server.lost.add('DELETE $schedulePath/rs_1');
    await open(tester);
    await press(tester, 'demo@example.com');
    await press(tester, '刪除');
    expect(find.text('刪除這份報表寄送？'), findsOneWidget);
    expect(has('每天 09:30\n刪除後不能復原。'), findsOneWidget);
    await press(tester, '刪除');
    expect(has('不確定有沒有做完'), findsOneWidget);
    expect(find.text('已刪除報表寄送'), findsNothing);
    await press(tester, '刪除');
    expect(find.text('已刪除報表寄送'), findsOneWidget);
    expect(find.text('demo@example.com'), findsNothing);
  });

  testWidgets('讀不到使用者名單時不能新增，也不說成已經刪除', (tester) async {
    server.broken.add('/api/admin/users');
    await open(tester);
    await tester.pump(const Duration(seconds: 3));
    expect(has('讀不到使用者名單'), findsOneWidget);
    expect(find.text('已經刪除的使用者'), findsNothing);
    server.broken.clear();
    await press(tester, '再試一次');
    expect(find.text('demo@example.com'), findsOneWidget);
  });
}
