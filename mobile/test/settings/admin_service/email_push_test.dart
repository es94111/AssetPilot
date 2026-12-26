// 後台的寄信與推播：先確認收件人、寄的時候不能重按、不知道有沒有寄出時不能說錯。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/admin/admin_parts.dart' show AdminJob;
import 'package:assetpilot/screens/admin/email_section.dart';
import 'package:assetpilot/screens/admin/push_section.dart';
import 'package:assetpilot/screens/admin_screen.dart';
import 'package:assetpilot/screens/settings/phone_notifications_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../steps.dart';
import 'service_fixture.dart';

const _send = 'POST $mailPath';

void main() {
  late ServiceServer server;
  setUp(() async {
    server = ServiceServer()..beAdmin();
    await server.install();
  });

  Future<void> send(WidgetTester tester) async {
    await press(tester, '寄一封測試信給我');
    await press(tester, '寄出');
  }

  testWidgets('寄信：先寫出寄到哪裡，取消就不寄，寄好說寄到哪裡', (tester) async {
    await openPage(tester, const EmailSection(canWrite: true));
    expect(find.text('SMTP'), findsNWidgets(2));
    expect(find.text('Resend'), findsNWidgets(2));
    expect(find.text('SMTP_PASSWORD'), findsNothing);
    await press(tester, '怎麼設定');
    expect(find.text('SMTP_PASSWORD'), findsOneWidget);

    await press(tester, '寄一封測試信給我');
    expect(find.text('demo@example.com'), findsOneWidget);
    expect(has('沒有任何帳目'), findsOneWidget);
    await press(tester, '先不要');
    expect(server.writes, isEmpty);
    await send(tester);
    expect(server.to(_send), hasLength(1));
    expect(has('已經寄到 demo@example.com，用的是 Resend'), findsOneWidget);
  });

  testWidgets('寄的時候不能重按，離開再回來也一樣；登出後看不到結果', (tester) async {
    // 登出時清不清得掉，要從真的登入開始看。
    await ApiClient.instance.init();
    server.hold = Completer();
    await openPage(tester, const EmailSection(canWrite: true));
    await send(tester);
    expect(has('正在寄'), findsOneWidget);
    await openPage(tester, const EmailSection(canWrite: true));
    expect(has('正在寄'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(RegExp('寄一封測試信給我')).first);
    await settle(tester);
    expect(find.text('寄出'), findsNothing);
    server.hold!.complete();
    await settle(tester);
    expect(server.to(_send), hasLength(1));
    expect(has('已經寄到 demo@example.com'), findsOneWidget);
    await ApiClient.instance.logout();
    await settle(tester);
    expect(AdminJob.mail.result, isNull);
  });

  testWidgets('沒收到回應、閘道錯誤、看不懂的回應都說不確定；知道原因時說原因', (tester) async {
    await openPage(tester, const EmailSection(canWrite: true));
    server.lost.add(_send);
    await send(tester);
    expect(has('不確定有沒有寄出'), findsOneWidget);
    for (final odd in [
      http.Response('<html>504</html>', 504),
      http.Response('<html>ok</html>', 200),
      reply({'error': '伺服器發生錯誤，請稍後再試'}, 500),
    ]) {
      server.garbled[_send] = odd;
      await send(tester);
      expect(has('不確定有沒有寄出'), findsOneWidget);
      expect(has('已經寄到'), findsNothing);
    }
    server.refused[_send] = (500, {'error': '535 authentication failed'});
    await send(tester);
    expect(find.text('沒有寄出：535 authentication failed'), findsOneWidget);
    server.refused[_send] = (429, {'error': '請求過於頻繁，請稍後再試'});
    await send(tester);
    expect(find.text('請求過於頻繁，請稍後再試'), findsOneWidget);
  });

  testWidgets('沒有備援、還沒設定、只能看', (tester) async {
    server.admin['email-providers'] = {
      'primary': 'smtp',
      'fallback': '',
      'configured': {'smtp': true, 'resend': false},
    };
    await openPage(tester, const EmailSection(canWrite: true));
    expect(has('主要的壞掉時就寄不出去'), findsOneWidget);
    server.admin['email-providers'] = {
      'primary': '',
      'fallback': '',
      'configured': {'smtp': false, 'resend': false},
    };
    await openPage(tester, const EmailSection(canWrite: true));
    expect(has('還沒設定寄信服務'), findsOneWidget);
    expect(find.text('寄一封測試信給我'), findsNothing);
    expect(find.text('怎麼設定'), findsOneWidget);

    server
      ..admin['email-providers'] = {
        'primary': 'smtp',
        'fallback': '',
        'configured': {'smtp': true, 'resend': false},
      }
      ..beAdmin(superAdmin: false);
    await openPage(tester, const EmailSection(canWrite: false));
    expect(find.text('你是一般管理員，這裡只能看。'), findsOneWidget);
    expect(find.text('寄一封測試信給我'), findsNothing);
    expect(find.text('怎麼設定'), findsNothing);
  });

  testWidgets('推播：瀏覽器與手機分開說，可以去試一則', (tester) async {
    await openPage(tester, const PushSection(canWrite: true));
    expect(find.text('已設定'), findsOneWidget);
    expect(find.text('可以用'), findsOneWidget);
    expect(find.text('還沒設定'), findsOneWidget);
    await press(tester, find.text('怎麼設定').last);
    expect(find.text('APNS_KEY'), findsOneWidget);
    await press(tester, '到「手機通知」試一則');
    expect(find.byType(PhoneNotificationsScreen), findsOneWidget);
  });

  testWidgets('推播不能用、舊伺服器沒有手機通知、只能看', (tester) async {
    server
      ..noPhones = true
      ..admin['push'] = {'enabled': false, 'publicKey': ''}
      ..beAdmin(superAdmin: false);
    await openPage(tester, const PushSection(canWrite: false));
    expect(has('推播不能用'), findsOneWidget);
    expect(find.text('這裡還讀不到'), findsOneWidget);
    expect(find.text('怎麼設定'), findsNothing);
  });

  testWidgets('從後台首頁進來再回去，首頁的狀態會更新', (tester) async {
    server.reports = [demoReports()[1]];
    await openPage(tester, const AdminScreen(canWrite: true));
    expect(has('沒有寄成功'), findsWidgets);
    await press(tester, '報表寄送');
    await press(tester, 'mei@example.com');
    await press(tester, '刪除');
    await press(tester, '刪除');
    expect(server.reports, isEmpty);
    await press(tester, find.byTooltip('返回'));
    expect(find.text('都正常'), findsOneWidget);
    expect(find.text('沒有排程'), findsOneWidget);
  });
}
