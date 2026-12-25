// 交易已經入帳、只差照片的草稿，說法要正確。
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/offline/offline_draft_store.dart';
import 'package:assetpilot/screens/offline_drafts_screen.dart';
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

void main() {
  setUp(() async {
    OfflineDraftStore.overrideBackend = <String, String>{};
    await OfflineDraftService.instance.bind(userId: 'u', ledgerId: '');
  });
  tearDown(() {
    OfflineDraftService.instance.pause();
    OfflineDraftStore.overrideBackend = null;
    OfflineDraftStore.overridePhotosDirectory = null;
    ApiClient.testClientFactory = null;
  });

  testWidgets('捨棄已經入帳的草稿時，不能說不會計入任何帳目', (tester) async {
    await OfflineDraftService.instance.save(
      payload: {'type': 'expense', 'amount': 120, 'date': '2026-12-24'},
      postedTransactionId: 'created',
    );
    await tester.pumpWidget(const MaterialApp(home: OfflineDraftsScreen()));
    await tester.pumpAndSettle();
    expect(
      find.text(trKey('uiAppTxDraftPosted', {'count': 1})),
      findsOneWidget,
    );
    expect(find.text(trKey('uiAppTxDraftPostedHint')), findsOneWidget);
    await tester.tap(find.text(trKey('uiAppTxDraftDiscard')));
    await tester.pumpAndSettle();
    // 說明前面還寫了是哪一筆。
    expect(
      find.textContaining(trKey('offlineDraftsDiscardPostedHint')),
      findsOneWidget,
    );
    expect(find.textContaining('不會計入任何帳目'), findsNothing);
  });

  testWidgets('照片連本機副本都沒存成時，不能說之後可以補傳', (tester) async {
    final dir = Directory.systemTemp.createTempSync('review66b');
    addTearDown(() => dir.deleteSync(recursive: true));
    final photo = File('${dir.path}/a.png')
      ..writeAsBytesSync(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        ),
      );
    // 存放副本的位置已經被一個檔案占用，等同空間不足或加密失敗。
    OfflineDraftStore.overridePhotosDirectory = Directory(photo.path);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/image_picker'),
      (call) async => call.method == 'pickMultiImage' ? [photo.path] : null,
    );
    http.Client client() => MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/attachments')) return _json({'error': '忙碌'}, 503);
      return switch ((request.method, path)) {
        ('GET', '/api/accounts') => _json([
          {'id': 'cash', 'name': 'cash', 'category': 'cash', 'currency': 'TWD'},
        ]),
        ('GET', '/api/categories') => _json([
          {'id': 'food', 'name': '餐飲', 'type': 'expense', 'parentId': ''},
          {'id': 'lunch', 'name': '午餐', 'type': 'expense', 'parentId': 'food'},
        ]),
        ('POST', '/api/transactions') => _json({
          'id': 'created',
          'inserted': true,
        }, 201),
        _ => _json({'error': 'not found'}, 404),
      };
    });
    ApiClient.testClientFactory = client;
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .push<void>(
            MaterialPageRoute(
              builder: (_) => const TransactionFormScreen(
                initialType: 'expense',
                initialAmount: '120',
                initialAccount: 'cash',
                initialCategory: '午餐',
              ),
            ),
          );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-photo')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(trKey('mobileLegacyChooseFromGallery')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(trKey('uiAddSave')));
      var said = false;
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
        said |= find
            .text(trKey('offlineDraftsPostedPhotoHint'))
            .evaluate()
            .isNotEmpty;
      }
      await tester.pumpAndSettle();
      expect(find.byType(TransactionFormScreen), findsNothing);
      final drafts = await OfflineDraftService.instance.list();
      final kept = drafts.expand((draft) => draft.photoPaths).length;
      expect(kept, 0, reason: '前提：照片沒有留下副本');
      expect(said, isFalse, reason: '沒有照片可以補傳，卻請使用者去補傳');
    }, client);
  });
}
