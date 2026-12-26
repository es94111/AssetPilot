// API 權杖與 Webhook：新增、只顯示一次的密鑰、修改、撤銷、刪除，以及沒收到回應時。
import 'package:assetpilot/screens/settings/api/api_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../steps.dart' show enabled, has, openPage, press, settle, type;
import 'connect_fixture.dart';

void main() {
  late ConnectServer server;
  setUp(() async {
    server = ConnectServer();
    await server.install();
  });

  Future<void> open(WidgetTester tester) =>
      openPage(tester, const ApiIntegrationScreen());

  /// 對話框裡還看得到密鑰。
  bool shows(String secret) => find.text(secret).evaluate().isNotEmpty;

  testWidgets('清單：最後使用、到期、權限；不能用的收起來', (tester) async {
    await open(tester);
    expect(has('只想記帳的話用不到'), findsOneWidget);
    expect(has('最後使用 今天 18:00・2027/2/22 到期'), findsOneWidget);
    expect(find.text('讀取交易、新增交易、查詢帳本匯率'), findsOneWidget);
    expect(has('還沒用過・5 天後到期'), findsOneWidget);
    expect(find.text('舊手機'), findsNothing);
    await press(tester, '已經不能用的（2）');
    expect(find.text('已撤銷・還沒用過'), findsOneWidget);
    expect(find.text('2026/11/24 已到期・還沒用過'), findsOneWidget);
    // 網址不寫 https://，停用與沒送到看得出來。
    expect(find.text('hooks.example.com/assetpilot'), findsOneWidget);
    expect(has('上次沒送到 今天 19:00'), findsOneWidget);
    expect(has('已停用・上次送到 今天 15:00'), findsOneWidget);
  });

  testWidgets('新增權杖：少填會說明，建好後複製了才關得掉', (tester) async {
    final clipboard = FakeClipboard(tester);
    await open(tester);
    await press(tester, '新增權杖');
    await press(tester, '讀取交易');
    await press(tester, '建立權杖');
    expect(find.text('請輸入名稱'), findsOneWidget);
    expect(find.text('至少勾一個'), findsOneWidget);
    expect(server.writes, isEmpty);

    await type(tester, '名稱', '  家裡  ');
    await press(tester, '查詢帳本匯率');
    await press(tester, '讀取交易');
    await press(tester, '建立權杖');
    expect(server.sent('POST /api/user/api-tokens').single, {
      'name': '家裡',
      'scopes': ['transactions:read', 'rates:read'],
      'expiresAt': now.add(const Duration(days: 90)).toIso8601String(),
    });
    expect(find.text('權杖建好了，現在就複製'), findsOneWidget);
    expect(shows('fake-token-1'), isTrue);
    expect(enabled(tester, '存好了，關閉'), isFalse);

    // 還沒存好就按返回：留在原地，讓人自己確認。
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(shows('fake-token-1'), isTrue);
    expect(find.text('我已經自己存好了'), findsOneWidget);

    await press(tester, find.bySemanticsLabel('複製：API 權杖'));
    expect(clipboard.text, 'fake-token-1');
    expect(find.text('已複製'), findsOneWidget);
    await press(tester, '存好了，關閉');
    expect(shows('fake-token-1'), isFalse);
    expect(find.text('家裡'), findsOneWidget);
  });

  testWidgets('複製失敗不說已複製，自己確認存好才能關', (tester) async {
    FakeClipboard(tester).works = false;
    await open(tester);
    await press(tester, '新增權杖');
    await type(tester, '名稱', '家裡');
    await press(tester, '建立權杖');
    await press(tester, find.bySemanticsLabel('複製：API 權杖'));
    expect(find.text('已複製'), findsNothing);
    expect(has('沒有複製到'), findsOneWidget);
    expect(enabled(tester, '存好了，關閉'), isFalse);
    await press(tester, '我已經自己存好了');
    expect(enabled(tester, '存好了，關閉'), isTrue);
  });

  testWidgets('長按密鑰不會跳出系統的選單，報讀聽得到；連線位址不是密鑰，照樣能選', (tester) async {
    await open(tester);
    await press(tester, '新增權杖');
    await type(tester, '名稱', '家裡');
    await press(tester, '建立權杖');
    await tester.longPress(find.text('fake-token-1'));
    await settle(tester);
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    expect(
      find.ancestor(
        of: find.text('fake-token-1'),
        matching: find.byType(SelectableText),
      ),
      findsNothing,
    );
    expect(find.bySemanticsLabel(RegExp('fake-token-1')), findsOneWidget);
  });

  testWidgets('離開 App 時先蓋住密鑰，回來再顯示', (tester) async {
    await open(tester);
    await press(tester, '新增權杖');
    await type(tester, '名稱', '家裡');
    await press(tester, '建立權杖');
    expect(shows('fake-token-1'), isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(shows('fake-token-1'), isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(shows('fake-token-1'), isTrue);
  });

  testWidgets('建立時沒收到回應：說明看不到內容，離開表單再建立也只會有一個', (tester) async {
    server.lost.add('POST /api/user/api-tokens');
    await open(tester);
    await press(tester, '新增權杖');
    await type(tester, '名稱', '家裡');
    await press(tester, '查詢帳本匯率');
    await press(tester, '建立權杖');
    expect(has('沒收到回應，所以看不到這次的內容'), findsOneWidget);
    expect(find.text('權杖建好了，現在就複製'), findsNothing);
    // 填的內容都還在。
    expect(find.text('家裡'), findsOneWidget);
    expect(find.text('再試一次'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await settle(tester);
    await press(tester, '不存，離開');
    await press(tester, '新增權杖');
    await type(tester, '名稱', '公司');
    await press(tester, '建立權杖');
    expect(server.writes, [
      'POST /api/user/api-tokens',
      'DELETE /api/user/api-tokens/n1',
      'POST /api/user/api-tokens',
    ]);
    expect(shows('fake-token-2'), isTrue);
    expect(
      [
        for (final t in server.tokens)
          if (t['status'] == 'active') t['name'],
      ],
      ['公司', '家裡的自動化', '備份程式'],
    );
  });

  testWidgets('內容不是 JSON 也是不確定；伺服器拒絕時照它的說明', (tester) async {
    server.refused['POST /api/user/api-tokens'] = (
      200,
      '<html>登入 Wi-Fi</html>',
    );
    await open(tester);
    await press(tester, '新增權杖');
    await type(tester, '名稱', '家裡');
    await press(tester, '建立權杖');
    expect(has('沒收到回應，所以看不到這次的內容'), findsOneWidget);
    server.refused['POST /api/user/api-tokens'] = (
      400,
      {'error': '啟用中的 API Token 已達上限（20 組）'},
    );
    await press(tester, '再試一次');
    expect(has('已達上限（20 組）'), findsOneWidget);
    expect(server.writes.where((line) => line.startsWith('DELETE')), isEmpty);
  });

  testWidgets('送出以前就連不上：說確定沒有改', (tester) async {
    await open(tester);
    await press(tester, '新增權杖');
    await type(tester, '名稱', '家裡');
    server.broken.add('/api/user/api-tokens');
    await press(tester, '建立權杖');
    expect(has('伺服器暫時沒有回應。內容都留著'), findsOneWidget);
    expect(server.writes, isEmpty);
  });

  testWidgets('修改權杖：只送改過的，沒改就不送', (tester) async {
    await open(tester);
    await press(tester, '家裡的自動化');
    expect(find.text('ap_api_Zx81kQ0…'), findsOneWidget);
    expect(find.text('新增交易'), findsOneWidget);
    await press(tester, '編輯');
    expect(find.text('2027/2/22 到期'), findsOneWidget);
    await press(tester, '儲存');
    expect(server.writes, isEmpty);

    await press(tester, '編輯');
    await press(tester, '新增交易');
    await press(tester, '2027/2/22 到期');
    await press(tester, '不會到期');
    await press(tester, '儲存');
    expect(server.sent('PATCH /api/user/api-tokens/t1').single, {
      'scopes': ['transactions:read', 'rates:read'],
      'expiresAt': null,
    });
    expect(find.text('已改好'), findsOneWidget);
    // 內容頁跟著更新。
    expect(find.text('不會到期'), findsOneWidget);
    expect(find.text('新增交易'), findsNothing);
  });

  testWidgets('撤銷權杖：先說清楚是哪一個，別處先撤銷了也算完成', (tester) async {
    await open(tester);
    await press(tester, '備份程式');
    await press(tester, '撤銷');
    expect(find.text('撤銷這個權杖？'), findsOneWidget);
    expect(find.text('備份程式'), findsNWidgets(2));
    expect(has('撤銷後不能恢復'), findsOneWidget);
    server.refused['DELETE /api/user/api-tokens/t2'] = (
      404,
      {'error': '找不到此 API Token'},
    );
    server.tokens.firstWhere((t) => t['id'] == 't2')['status'] = 'revoked';
    await press(tester, '撤銷');
    expect(find.text('已撤銷「備份程式」'), findsOneWidget);
    expect(find.text('備份程式'), findsNothing);
    expect(find.text('已經不能用的（3）'), findsOneWidget);
  });

  testWidgets('新增 Webhook：檢查網址與事件，密鑰只出現一次', (tester) async {
    FakeClipboard(tester);
    await open(tester);
    await press(tester, '新增 Webhook');
    await press(tester, '建立 Webhook');
    expect(find.text('請輸入網址'), findsOneWidget);
    await type(tester, '通知到哪個網址', 'http://hooks.example.com');
    for (final event in ['新增交易時', '修改交易時', '刪除交易時']) {
      await press(tester, event);
    }
    await press(tester, '建立 Webhook');
    expect(find.text('網址要用 https:// 開頭'), findsOneWidget);
    expect(find.text('至少勾一個'), findsOneWidget);
    expect(server.writes, isEmpty);

    await type(tester, '通知到哪個網址', ' https://new.example.com ');
    await press(tester, '刪除交易時');
    await press(tester, '新增交易時');
    server.lost.add('POST /api/user/webhooks');
    await press(tester, '建立 Webhook');
    await press(tester, '再試一次');
    // 第一次其實建好了，沒有人拿到密鑰的那個要刪掉。
    expect(server.writes, [
      'POST /api/user/webhooks',
      'DELETE /api/user/webhooks/n1',
      'POST /api/user/webhooks',
    ]);
    expect(server.sent('POST /api/user/webhooks').last, {
      'url': 'https://new.example.com',
      'events': ['transaction.created', 'transaction.deleted'],
    });
    expect(find.text('Webhook 建好了，現在就複製密鑰'), findsOneWidget);
    expect(shows('fake-hook-2'), isTrue);
    await press(tester, '怎麼確認是 AssetPilot 送的');
    expect(has('X-AssetPilot-Signature'), findsOneWidget);
  });

  testWidgets('Webhook 內容：結果、原因、開關', (tester) async {
    await open(tester);
    await press(tester, 'hooks.example.com/assetpilot');
    expect(find.text('交易新增、交易修改、交易刪除'), findsOneWidget);
    expect(find.text('等一下再試'), findsOneWidget);
    expect(find.text('對方的伺服器出錯（HTTP 503）。'), findsOneWidget);
    expect(find.text('HTTP 503'), findsNothing);
    expect(find.text('對方網站的安全憑證有問題。'), findsOneWidget);
    expect(find.text('x509: certificate has expired'), findsOneWidget);
    expect(find.text('交易刪除・試了 5 次'), findsOneWidget);
    expect(find.text('交易新增・HTTP 200'), findsOneWidget);
    expect(find.text('等著送出'), findsOneWidget);

    server.refused['PATCH /api/user/webhooks/h1'] = (503, {'error': 'x'});
    await press(tester, '送出通知');
    expect(has('不確定有沒有改好'), findsOneWidget);
    expect(tester.widget<ApSwitch>(find.byType(ApSwitch)).value, isTrue);
    await press(tester, '送出通知');
    expect(server.sent('PATCH /api/user/webhooks/h1').last, {'active': false});
    expect(tester.widget<ApSwitch>(find.byType(ApSwitch)).value, isFalse);
    expect(has('不確定有沒有改好'), findsNothing);
  });

  testWidgets('修改與刪除 Webhook', (tester) async {
    await open(tester);
    await press(tester, 'n8n.example.org/webhook/7f3');
    await press(tester, '編輯');
    await type(tester, '通知到哪個網址', 'https://n8n.example.org/webhook/8a4');
    await press(tester, '存好修改');
    expect(server.sent('PATCH /api/user/webhooks/h2').single, {
      'url': 'https://n8n.example.org/webhook/8a4',
    }, reason: '只送改過的，才不會蓋掉別處剛改的事件');
    expect(find.text('n8n.example.org/webhook/8a4'), findsOneWidget);
    await press(tester, '編輯');
    await press(tester, '存好修改');
    expect(server.writes, hasLength(1), reason: '沒改就不送');
    await press(tester, '刪除');
    expect(has('送出的紀錄也會一起刪除'), findsOneWidget);
    await press(tester, '刪除');
    expect(server.writes.last, 'DELETE /api/user/webhooks/h2');
    expect(find.text('已刪除 Webhook'), findsOneWidget);
    expect(has('n8n.example.org'), findsNothing);
  });

  testWidgets('沒有資料、讀不到、舊伺服器、離線', (tester) async {
    server
      ..tokens = []
      ..broken.add('/api/user/webhooks');
    await open(tester);
    expect(find.text('還沒有權杖'), findsOneWidget);
    expect(has('伺服器暫時沒有回應'), findsOneWidget);
    // 還不知道有幾個時，不給新增。
    expect(find.text('新增 Webhook'), findsNothing);

    server.refused['GET /api/user/api-tokens'] = (404, '<html>404</html>');
    await openPage(tester, const ApiIntegrationScreen(key: ValueKey('old')));
    expect(has('伺服器還是舊的版本'), findsOneWidget);
    server.broken.clear();
    await press(tester, find.text('再試一次').last);
    expect(has('hooks.example.com'), findsOneWidget);
  });

  testWidgets('觸控大小與名稱', (tester) async {
    final handle = tester.ensureSemantics();
    for (final steps in [
      <String>[],
      ['新增權杖'],
      ['家裡的自動化'],
      ['新增 Webhook'],
      ['hooks.example.com/assetpilot'],
    ]) {
      await open(tester);
      for (final step in steps) {
        await press(tester, step);
      }
      for (final rule in [
        androidTapTargetGuideline,
        labeledTapTargetGuideline,
      ]) {
        await expectLater(tester, meetsGuideline(rule), reason: '$steps');
      }
    }
    handle.dispose();
  });
}
