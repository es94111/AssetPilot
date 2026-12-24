import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/app.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/offline/offline_draft_core.dart';
import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/offline/offline_draft_store.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

http.Response _json(Object value, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(value)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

/// 伺服器收到新增交易後，回應沒有送回手機（逾時或閘道錯誤）。
Future<List<Map<String, dynamic>>> _saveWithLostReply(
  WidgetTester tester,
  String type,
) async {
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
        return _json({'error': 'gateway timeout'}, 504);
      default:
        return _json({'error': 'not found'}, 404);
    }
  });
  await tester.pumpWidget(const AssetPilotApp());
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
  final save = find.text(trKey('commonSave'));
  await tester.ensureVisible(save.last);
  await tester.tap(save.last);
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
      final posted = await _saveWithLostReply(tester, type);

      expect(posted, hasLength(1));
      expect(posted.single['clientRef'], matches(RegExp(r'^[a-f0-9]{32}$')));
      final draft = (await OfflineDraftService.instance.list()).single;
      expect(draft.clientRef, posted.single['clientRef']);
      expect(buildSubmitBody(draft), posted.single);
    });
  }
}
