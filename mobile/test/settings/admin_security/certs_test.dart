// 網站憑證：貼上、替換、刪除，私鑰不會顯示也不會留著。
import 'package:assetpilot/screens/admin/certs_section.dart';
import 'package:flutter/rendering.dart' show RenderEditable;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'security_fixture.dart';

const _origin = '/api/admin/certs/origin';
// 假的內容，只看有沒有原樣送出。
const _pem = '-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----\n';
const _key = '-----BEGIN PRIVATE KEY-----\nNOTAKEY\n-----END PRIVATE KEY-----';

void main() {
  late SecurityServer server;
  setUp(() async {
    server = SecurityServer();
    await server.install();
  });

  Future<void> open(WidgetTester tester, {bool canWrite = true}) =>
      openPage(tester, CertsSection(canWrite: canWrite));

  testWidgets('第一次貼上：原樣送出，送完清空，提醒要重新啟動', (tester) async {
    await open(tester);
    expect(find.text('刪除憑證'), findsNothing);
    await press(tester, '貼上新的憑證或私鑰');
    expect(enabled(tester, '換上'), isFalse);
    await type(tester, '憑證', _pem);
    await type(tester, '私鑰', _key);
    // 報讀和畫面都看不到私鑰。
    expect(
      find.semantics.byPredicate(
        (node) => '${node.label}${node.value}'.contains('NOTAKEY'),
      ),
      findsNothing,
    );
    expect(
      find.byElementPredicate(
        (element) => switch (element.renderObject) {
          RenderEditable(:final text) => text!.toPlainText().contains(
            'NOTAKEY',
          ),
          _ => false,
        },
      ),
      findsNothing,
    );
    await press(tester, '換上');
    expect(server.sent('POST $_origin').single, {'cert': _pem, 'key': _key});
    expect(find.text('已經換上新的憑證。 重新啟動伺服器後才會生效。'), findsOneWidget);
    for (final field in tester.widgetList<EditableText>(
      find.byType(EditableText, skipOffstage: false),
    )) {
      expect(field.controller.text, isEmpty);
    }
    expect(find.text('刪除憑證'), findsWidgets);
    expect(find.text('刪除私鑰'), findsWidgets);
  });

  testWidgets('替換已經有的：先問，拒絕時留著內容並照原因說', (tester) async {
    server
      ..certs = {
        'originCert': cert(),
        'originKeyExists': true,
        'originCa': null,
      }
      ..refused['POST $_origin'] = (
        400,
        {'error': '和目前已部署的憑證或私鑰不相配，請把憑證和私鑰一起上傳'},
      );
    await open(tester);
    await press(tester, '貼上新的憑證或私鑰');
    await type(tester, '憑證', _pem);
    await press(tester, '換上');
    expect(find.text('換掉現在放的檔案？'), findsOneWidget);
    expect(server.writes, isEmpty);
    await press(tester, '換上');
    expect(server.sent('POST $_origin').single, {'cert': _pem});
    expect(has('不相配，請把憑證和私鑰一起上傳'), findsOneWidget);
    await press(tester, '先不要');
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).first)
          .controller
          .text,
      _pem,
    );
    // 還有沒送出的內容，離開前先問。
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('繼續編輯'), findsOneWidget);
  });

  testWidgets('連續換兩次、途中讀取失敗：每一次成功都要清掉私鑰', (tester) async {
    await open(tester);
    bool empty() => tester
        .widgetList<EditableText>(
          find.byType(EditableText, skipOffstage: false),
        )
        .every((field) => field.controller.text.isEmpty);
    await press(tester, '貼上新的憑證或私鑰');
    await type(tester, '私鑰', _key);
    await press(tester, '換上');
    expect(empty(), isTrue);
    // 上面還留著「已經換上」的提示，欄位也還打開著。
    await type(tester, '私鑰', _key);
    server
      ..lost.add('POST $_origin')
      ..refused['GET /api/admin/certs'] = (500, {'error': '內部錯誤'});
    await press(tester, '換上');
    await press(tester, '換上');
    expect(has('不確定有沒有做完'), findsOneWidget);
    await press(tester, '換上');
    expect(empty(), isTrue);
    expect(has('已經換上新的憑證'), findsOneWidget);
  });

  testWidgets('沒收到回應：重讀現在的樣子，不說已經換上', (tester) async {
    server.lost.add('POST $_origin/ca');
    await open(tester);
    await press(tester, '貼上根憑證');
    await type(tester, 'Cloudflare 的根憑證', _pem);
    await press(tester, '換上');
    expect(has('不確定有沒有做完'), findsOneWidget);
    expect(has('已經換上'), findsNothing);
    expect(find.text('刪除根憑證'), findsWidgets);
  });

  testWidgets('刪除私鑰要打字，刪除憑證與根憑證各送各的', (tester) async {
    server.certs = {
      'originCert': cert(),
      'originKeyExists': true,
      'originCa': cert(),
    };
    await open(tester);
    await press(tester, '刪除私鑰');
    expect(has('刪除後不能復原'), findsOneWidget);
    expect(enabled(tester, '刪除私鑰'), isFalse);
    await tester.enterText(find.byType(TextField).last, '刪除私鑰');
    await tester.pump();
    await press(tester, '刪除私鑰');
    expect(
      server.writes.last.url.query,
      'target=key&confirm=DELETE_ORIGIN_KEY',
    );
    expect(has('已刪除私鑰，憑證還在'), findsOneWidget);
    await press(tester, '刪除憑證');
    expect(has('Cloudflare 可能連不到這個網站'), findsOneWidget);
    await press(tester, '刪除憑證');
    expect(server.writes.last.url.query, 'target=cert');
    await press(tester, '刪除根憑證');
    await press(tester, '刪除根憑證');
    expect(server.writes.last.url.path, '$_origin/ca');
    expect(server.writes, hasLength(3));
    expect(find.text('沒有放'), findsNWidgets(3));
  });

  testWidgets('過期、快過期與讀不懂', (tester) async {
    server.certs = {
      'originCert': cert(to: 'Jan  5 00:00:00 2027 GMT'),
      'originKeyExists': true,
      'originCa': {'error': '憑證格式錯誤：x509'},
    };
    await open(tester);
    expect(has('到期'), findsOneWidget);
    expect(find.text('憑證格式錯誤：x509'), findsOneWidget);
    expect(find.text('讀不懂'), findsOneWidget);
  });

  testWidgets('只能看的管理員：沒有貼上與刪除', (tester) async {
    server.certs = {
      'originCert': cert(),
      'originKeyExists': true,
      'originCa': cert(),
    };
    await open(tester, canWrite: false);
    expect(find.text('已設定'), findsOneWidget);
    expect(has('貼上'), findsNothing);
    expect(has('刪除'), findsNothing);
  });
}
