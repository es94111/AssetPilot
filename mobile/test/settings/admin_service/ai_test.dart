// 後台的通知辨識：金鑰不顯示、沒改就不送、要清掉得明確勾選，別人先改過時先給看。
import 'package:assetpilot/screens/admin/ai_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../steps.dart';
import 'service_fixture.dart';

const _put = 'PUT $aiPath';
const _test = 'POST $aiPath';

void main() {
  late ServiceServer server;
  setUp(() async {
    server = ServiceServer()..beAdmin();
    await server.install();
  });

  Future<void> open(WidgetTester tester, {bool canWrite = true}) =>
      openPage(tester, AiSection(canWrite: canWrite));

  TextField keyField(WidgetTester tester) => tester
      .widgetList<TextField>(find.byType(TextField))
      .firstWhere((field) => field.obscureText);

  testWidgets('只改模型：不送金鑰；存金鑰後輸入框清空', (tester) async {
    await open(tester);
    expect(find.text('已設定，不會顯示內容。留空就繼續用現在的。'), findsOneWidget);
    expect(keyField(tester).controller!.text, isEmpty);
    expect(enabled(tester, '存好修改'), isFalse);
    await type(tester, '模型名稱', 'demo-large');
    await press(tester, '存好修改');
    expect(server.sent(_put).single, {
      'endpoint': 'https://api.example.com/v1/chat/completions',
      'model': 'demo-large',
      'enabled': true,
      'version': 3,
    });
    expect(find.text('已存好'), findsOneWidget);

    await type(tester, 'API 金鑰', 'fake-key-for-test');
    await press(tester, '存好修改');
    expect(server.sent(_put).last['apiKey'], 'fake-key-for-test');
    expect(server.sent(_put).last['version'], 4);
    expect(keyField(tester).controller!.text, isEmpty);
    expect(find.text('fake-key-for-test'), findsNothing);
    expect(enabled(tester, '存好修改'), isFalse);
  });

  testWidgets('移除金鑰要勾選，會一起停止開放；取消勾選就不動', (tester) async {
    await open(tester);
    await press(tester, '移除現在的金鑰');
    await press(tester, '移除現在的金鑰');
    expect(enabled(tester, '存好修改'), isFalse);
    await press(tester, '移除現在的金鑰');
    await press(tester, '存好修改');
    expect(server.sent(_put).single, {
      'endpoint': 'https://api.example.com/v1/chat/completions',
      'model': 'demo-mini',
      'enabled': false,
      'version': 3,
      'apiKey': null,
    });
    expect(find.text('還沒設定。'), findsOneWidget);
    expect(find.text('測試連線'), findsNothing);
  });

  testWidgets('欄位留空、換網址沒填金鑰：說原因，內容都留著', (tester) async {
    await open(tester);
    await type(tester, '服務網址', ' ');
    await press(tester, '存好修改');
    expect(find.text('這一欄要填。'), findsOneWidget);
    expect(server.writes, isEmpty);
    await type(tester, '服務網址', 'https://other.example.com/v1');
    await press(tester, '存好修改');
    expect(find.text('更換 API 網址時，請重新輸入 API Key。'), findsOneWidget);
    expect(find.text('https://other.example.com/v1'), findsOneWidget);
    await press(tester, '放棄修改');
    expect(
      find.text('https://api.example.com/v1/chat/completions'),
      findsOneWidget,
    );
  });

  testWidgets('別人先改過：給看現在的內容，再存一次只蓋掉自己改的', (tester) async {
    await open(tester);
    await type(tester, '模型名稱', 'mine');
    server.ai = {
      ...server.ai,
      'version': 7,
      'model': 'theirs',
      'enabled': false,
    };
    await press(tester, '存好修改');
    expect(has('剛剛有人先改過了，還沒有存'), findsOneWidget);
    expect(find.text('theirs'), findsOneWidget);
    expect(find.text('mine'), findsOneWidget);
    expect(server.ai['model'], 'theirs');
    await press(tester, '存好修改');
    expect(server.sent(_put).last, {
      'endpoint': 'https://api.example.com/v1/chat/completions',
      'model': 'mine',
      // 沒有動過的照別人剛改的，不會改回去。
      'enabled': false,
      'version': 7,
    });
    expect(find.text('現在存的內容'), findsNothing);
  });

  testWidgets('存的時候沒收到回應：不說存好，內容與金鑰都留著', (tester) async {
    await open(tester);
    await type(tester, 'API 金鑰', 'fake-key-for-test');
    server.lost.add(_put);
    await press(tester, '存好修改');
    expect(has('不確定有沒有做完'), findsOneWidget);
    expect(find.text('已存好'), findsNothing);
    expect(keyField(tester).controller!.text, 'fake-key-for-test');
    // 已經重讀，再按一次用的是新的版本。
    await press(tester, '存好修改');
    expect(server.sent(_put).last['version'], 4);
    expect(find.text('已存好'), findsOneWidget);
  });

  testWidgets('測試連線：成功、說得出原因、不確定；有修改時不能測', (tester) async {
    await open(tester);
    await press(tester, '測試連線');
    expect(find.text('連線成功，範例通知辨識正確。'), findsOneWidget);
    server.refused[_test] = (502, {'error': 'API 服務拒絕授權，請檢查 Key。'});
    await press(tester, '測試連線');
    expect(find.text('API 服務拒絕授權，請檢查 Key。'), findsOneWidget);
    expect(find.text('連線成功，範例通知辨識正確。'), findsNothing);
    server.garbled[_test] = http.Response('<html></html>', 504);
    await press(tester, '測試連線');
    expect(has('不確定有沒有連上'), findsOneWidget);
    await type(tester, '模型名稱', 'x');
    await tester.pump();
    expect(find.text('測試連線'), findsNothing);
  });

  testWidgets('伺服器不能保存金鑰、只能看的管理員', (tester) async {
    server.ai = {...server.ai, 'hasApiKey': false, 'canStoreKey': false};
    await open(tester);
    expect(has('這台伺服器還不能保存金鑰'), findsOneWidget);
    expect(keyField(tester).enabled, isFalse);
    await press(tester, '怎麼設定');
    expect(find.text('NOTIFICATION_AI_SETTINGS_KEY'), findsOneWidget);

    server.beAdmin(superAdmin: false);
    await open(tester, canWrite: false);
    expect(find.text('demo-mini'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('存好修改'), findsNothing);
    expect(find.text('測試連線'), findsNothing);
  });

  testWidgets('有還沒存的修改時，離開會先問', (tester) async {
    await open(tester);
    await type(tester, '模型名稱', 'x');
    final state = tester.state<NavigatorState>(find.byType(Navigator).first);
    await state.maybePop();
    await settle(tester);
    expect(find.byType(AiSection), findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);
    expect(server.writes, isEmpty);
  });
}
