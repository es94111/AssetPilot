// AI 工具：怎麼連、連了哪些、各自能做什麼、中斷，以及個人憑證。
import 'package:assetpilot/screens/settings/ai/ai_tools_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../steps.dart' show enabled, has, openPage, press, settle, type;
import 'connect_fixture.dart';

const _chatGpt =
    '/api/user/mcp-oauth-connections/'
    'https%3A%2F%2Fchatgpt.com%2Foauth%2Fa.json';

void main() {
  late ConnectServer server;
  setUp(() async {
    server = ConnectServer();
    await server.install();
  });

  Future<void> open(WidgetTester tester) =>
      openPage(tester, const AiToolsScreen());

  bool on(WidgetTester tester, int index) =>
      tester.widget<ApSwitch>(find.byType(ApSwitch).at(index)).value;

  testWidgets('還沒連過：直接看到步驟，位址可以複製', (tester) async {
    final clipboard = FakeClipboard(tester);
    server
      ..connections = []
      ..credentials = [];
    await open(tester);
    expect(has('打開 ChatGPT 或 Claude 的設定'), findsOneWidget);
    expect(find.text('還沒有連上任何工具'), findsOneWidget);
    await press(tester, find.bySemanticsLabel('複製：連線位址'));
    expect(clipboard.text, 'https://asset.shao.one/api/mcp');
    expect(find.text('已複製'), findsOneWidget);
  });

  testWidgets('清單：最近用過的在前面，寫得出能做什麼；從別的 App 回來會更新', (tester) async {
    await open(tester);
    expect(has('打開 ChatGPT 或 Claude 的設定'), findsNothing);
    await press(tester, '要再連一個，怎麼做');
    expect(has('打開 ChatGPT 或 Claude 的設定'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('桌機的 Cursor')).dy,
      lessThan(tester.getTopLeft(find.text('ChatGPT')).dy),
    );
    expect(find.text('可用的查詢工具 2'), findsOneWidget);
    expect(find.text('個人憑證・最後使用 今天 19:30'), findsOneWidget);
    expect(find.text('可以看、新增'), findsOneWidget);

    server.connections = [
      ...server.connections,
      connectionRow('claude', 'Claude', used: Duration.zero),
    ];
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(find.text('Claude'), findsOneWidget);
    expect(find.text('只能看'), findsOneWidget);
  });

  testWidgets('寫入的開關馬上生效，沒收到回應時照伺服器現在的樣子', (tester) async {
    await open(tester);
    await press(tester, 'ChatGPT');
    expect([on(tester, 0), on(tester, 1)], [true, false]);
    await press(tester, '可以改備註');
    expect(server.sent('PATCH $_chatGpt').single, {'allowUpdateNote': true});
    expect(on(tester, 1), isTrue);

    server.lost.add('PATCH $_chatGpt');
    await press(tester, '可以新增');
    expect(has('不確定有沒有改好'), findsOneWidget);
    // 其實改好了，重讀後看得到。
    expect(on(tester, 0), isFalse);
  });

  testWidgets('期限和查詢按儲存才送，沒存就離開會先問', (tester) async {
    await open(tester);
    await press(tester, 'ChatGPT');
    expect(find.text('儲存'), findsNothing);
    await press(tester, '查詢預算');
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('要離開嗎？'), findsOneWidget);
    await press(tester, '繼續編輯');

    await press(tester, find.text('不會到期').last);
    await press(tester, '30 天');
    await press(tester, '儲存');
    final sent = server.sent('PATCH $_chatGpt').single;
    expect(sent['readTools'], hasLength(16));
    expect(sent['readTools'], isNot(contains('list_budgets')));
    expect(sent['expiresAt'], at(const Duration(days: 30)));
    expect(find.text('已改好'), findsOneWidget);
    expect(find.text('可用的查詢工具 16・新增'), findsOneWidget);
  });

  testWidgets('打開時別處改了查詢：跟著變，不會把舊的存回去', (tester) async {
    await open(tester);
    await press(tester, 'ChatGPT');
    server.connections = [
      {
        ...server.connections.single,
        'readTools': ['list_accounts', 'list_budgets'],
      },
    ];
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(find.text('儲存'), findsNothing, reason: '自己什麼都沒改');

    await press(tester, '查詢預算');
    await press(tester, '儲存');
    expect(server.sent('PATCH $_chatGpt').single, {
      'readTools': ['list_accounts'],
    });
  });

  testWidgets('中斷連線，別的地方先中斷了也會關掉內容頁', (tester) async {
    await open(tester);
    await press(tester, 'ChatGPT');
    await press(tester, '中斷');
    expect(find.text('中斷這個 AI 工具？'), findsOneWidget);
    expect(has('已經讀過的內容也收不回來'), findsOneWidget);
    await press(tester, '中斷');
    expect(server.writes, ['DELETE $_chatGpt']);
    expect(find.text('已中斷「ChatGPT」'), findsOneWidget);
    expect(find.text('ChatGPT'), findsNothing);

    await press(tester, '桌機的 Cursor');
    server.credentials.first['status'] = 'revoked';
    server.refused['PATCH /api/user/mcp-credentials/c1'] = (
      404,
      {'error': '找不到此憑證'},
    );
    await press(tester, '可以新增');
    expect(find.text('可以做什麼'), findsNothing);
    expect(find.text('還沒有連上任何工具'), findsOneWidget);
  });

  testWidgets('個人憑證：新增、只顯示一次、撤銷過的', (tester) async {
    final clipboard = FakeClipboard(tester);
    await open(tester);
    await press(tester, '進階：個人憑證');
    await press(tester, '已經不能用的（1）');
    expect(find.text('已撤銷・還沒用過'), findsOneWidget);
    await press(tester, '新增憑證');
    await press(tester, '建立憑證');
    expect(find.text('請輸入名稱'), findsOneWidget);
    await type(tester, '名稱', '筆電');
    await press(tester, '90 天');
    await press(tester, '不會到期');
    await press(tester, '建立憑證');
    expect(server.sent('POST /api/user/mcp-credentials').single, {
      'name': '筆電',
      'expiresAt': null,
    });
    expect(find.text('fake-mcp-1'), findsOneWidget);
    // 位址複製了不算存好憑證。
    await press(tester, find.bySemanticsLabel('複製：連線位址').last);
    expect(enabled(tester, '存好了，關閉'), isFalse);
    await press(tester, find.bySemanticsLabel('複製：個人憑證'));
    expect(clipboard.text, 'fake-mcp-1');
    await press(tester, '存好了，關閉');
    expect(find.text('fake-mcp-1'), findsNothing);
    expect(find.text('筆電'), findsOneWidget);
  });

  testWidgets('一半沒讀到：說清單可能不完整，再試一次只重讀那一半', (tester) async {
    server.broken.add('/api/user/mcp-oauth-connections');
    await open(tester);
    expect(find.text('有一部分沒有讀到，清單可能不完整。'), findsOneWidget);
    expect(find.text('桌機的 Cursor'), findsOneWidget);
    server.broken.clear();
    server.requests.clear();
    await press(tester, '再試一次');
    expect(find.text('ChatGPT'), findsOneWidget);
    expect(server.requests, hasLength(1));
  });

  testWidgets('觸控大小與名稱', (tester) async {
    final handle = tester.ensureSemantics();
    for (final steps in [
      <String>[],
      ['進階：個人憑證'],
      ['ChatGPT'],
      ['進階：個人憑證', '新增憑證'],
    ]) {
      await open(tester);
      for (final step in steps) {
        await press(tester, step);
      }
      await expectLater(
        tester,
        meetsGuideline(androidTapTargetGuideline),
        reason: '$steps',
      );
      await expectLater(
        tester,
        meetsGuideline(labeledTapTargetGuideline),
        reason: '$steps',
      );
    }
    await open(tester);
    final spoken = [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        if (node.getSemanticsData().hasAction(SemanticsAction.tap))
          node.label.replaceAll('\n', ' '),
    ];
    expect(spoken, contains('ChatGPT 可以看、新增 最後使用 今天 17:00'));
    handle.dispose();
  });
}
