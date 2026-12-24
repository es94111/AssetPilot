import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/offline/offline_draft_core.dart';
import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/offline/offline_draft_store.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

http.Response _json(Object value, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(value)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

/// 開啟記一筆的表單並按下儲存。[reply] 是伺服器對新增與上傳照片的回應，回傳所有新增的內容。
Future<List<Map<String, dynamic>>> _save(
  WidgetTester tester,
  String type, {
  http.Response Function(String path)? reply,
  bool photo = false,
  List<Map<String, dynamic>>? updates,
}) async {
  final posted = <Map<String, dynamic>>[];
  ApiClient.testClientFactory = () => MockClient((request) async {
    switch ((request.method, request.url.path)) {
      case ('GET', '/api/accounts'):
        return _json([
          for (final id in ['cash', 'bank'])
            {'id': id, 'name': id, 'category': 'cash', 'currency': 'TWD'},
        ]);
      case ('GET', '/api/categories'):
        return _json([
          {'id': 'food', 'name': '餐飲', 'type': 'expense', 'parentId': ''},
          {'id': 'lunch', 'name': '午餐', 'type': 'expense', 'parentId': 'food'},
        ]);
      case ('POST', '/api/transactions' || '/api/transactions/transfer'):
        posted.add(jsonDecode(request.body) as Map<String, dynamic>);
        return reply?.call(request.url.path) ??
            _json({'error': 'gateway timeout'}, 504);
      case ('PUT', final path) when updates != null:
        updates.add({
          ...jsonDecode(request.body) as Map<String, dynamic>,
          'path': path,
        });
        return _json({'ok': true});
      case ('POST', _) when request.url.path.endsWith('/attachments'):
        return reply!(request.url.path);
      default:
        return _json({'error': 'not found'}, 404);
    }
  });
  await tester.pumpWidget(const MaterialApp(home: Scaffold()));
  tester
      .state<NavigatorState>(find.byType(Navigator).first)
      .push<void>(
        MaterialPageRoute(
          builder: (_) => TransactionFormScreen(
            initialType: type,
            initialAmount: '120',
            initialAccount: 'cash',
            initialCategory: '午餐',
          ),
        ),
      );
  await tester.pumpAndSettle();
  if (type == 'transfer') {
    // 轉入帳戶沒有預設值。
    final to = find.byType(DropdownButtonFormField<String>).last;
    await tester.tap(to);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('bank').last);
    await tester.pumpAndSettle();
  }
  if (photo) {
    final details = find.text(trKey('uxTransactionDetails'));
    await tester.ensureVisible(details);
    await tester.tap(details);
    await tester.pumpAndSettle();
    final add = find.byIcon(Icons.photo_library_outlined);
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(find.text(trKey('mobileLegacyChooseFromGallery')));
    await tester.pumpAndSettle();
  }
  final save = find.text(trKey('commonSave'));
  await tester.ensureVisible(save.last);
  await tester.tap(save.last);
  // 讀取照片是真的檔案，要離開模擬的時間才會完成。
  bool open() => find.byType(TransactionFormScreen).evaluate().isNotEmpty;
  for (var i = 0; photo && open() && i < 40; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
  return posted;
}

void main() {
  setUp(() async {
    OfflineDraftStore.overrideBackend = <String, String>{};
    await OfflineDraftService.instance.bind(userId: 'u', ledgerId: '');
  });
  tearDown(() {
    OfflineDraftService.instance.pause();
    OfflineDraftStore.overrideBackend = null;
    ApiClient.testClientFactory = null;
  });

  for (final type in ['expense', 'transfer']) {
    testWidgets('$type：伺服器可能已經記好時，草稿沿用同一個識別碼，不會記成兩筆', (tester) async {
      final posted = await _save(tester, type);

      expect(posted, hasLength(1));
      expect(posted.single['clientRef'], matches(RegExp(r'^[a-f0-9]{32}$')));
      final draft = (await OfflineDraftService.instance.list()).single;
      expect(draft.clientRef, posted.single['clientRef']);
      expect(buildSubmitBody(draft), posted.single);
    });
  }

  void pickPhoto(WidgetTester tester) {
    final dir = Directory.systemTemp.createTempSync('submit-photo');
    OfflineDraftStore.overridePhotosDirectory = Directory('${dir.path}/drafts');
    addTearDown(() {
      OfflineDraftStore.overridePhotosDirectory = null;
      dir.deleteSync(recursive: true);
    });
    final photo = File('${dir.path}/a.png')..writeAsBytesSync(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        ),
      );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/image_picker'),
      (call) async => call.method == 'pickMultiImage' ? [photo.path] : null,
    );
  }

  testWidgets('已經記好、只有照片被拒絕時，關閉表單並說明，不會讓人再存一次', (tester) async {
    pickPhoto(tester);
    http.Response reply(String path) => path.endsWith('/attachments')
        ? _json({'error': '照片超過大小上限'}, 413)
        : _json({'id': 'created', 'inserted': true}, 201);

    final posted = await http.runWithClient(
      () => _save(tester, 'expense', reply: reply, photo: true),
      () => ApiClient.testClientFactory!(),
    );

    expect(posted, hasLength(1));
    expect(find.byType(TransactionFormScreen), findsNothing);
    expect(find.textContaining('照片超過大小上限'), findsOneWidget);
    expect(await OfflineDraftService.instance.list(), isEmpty);
  });

  testWidgets('已經記好、照片因為斷線沒有上傳時，草稿標成已入帳，只補傳照片', (tester) async {
    pickPhoto(tester);
    http.Response reply(String path) => path.endsWith('/attachments')
        ? _json({'error': '伺服器忙碌'}, 503)
        : _json({'id': 'created', 'inserted': true}, 201);

    await http.runWithClient(
      () => _save(tester, 'expense', reply: reply, photo: true),
      () => ApiClient.testClientFactory!(),
    );

    final draft = (await OfflineDraftService.instance.list()).single;
    expect(draft.postedTransactionId, 'created');
    expect(find.text(trKey('offlineDraftsPostedPhotoHint')), findsOneWidget);
  });

  testWidgets('伺服器說上次已經記好時，改用這次的內容更新', (tester) async {
    final updates = <Map<String, dynamic>>[];
    final posted = await _save(
      tester,
      'expense',
      reply: (_) => _json({'id': 'earlier', 'inserted': false}, 201),
      updates: updates,
    );

    expect(posted, hasLength(1));
    expect(updates, [
      {...posted.single, 'path': '/api/transactions/earlier'}
        ..remove('clientRef'),
    ]);
  });
}
