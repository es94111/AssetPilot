// 第 73 次審查：離線草稿。每個測試證明一個問題，修好後應該全部通過。
import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/offline/offline_draft_core.dart';
import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/offline/offline_draft_store.dart';
import 'package:assetpilot/screens/offline_drafts_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'add/add_harness.dart';
import 'entry/drafts_fixture.dart';

void main() {
  setUpAdd();
  setUpDrafts();

  Future<void> logIn(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'authCookie': 'authToken=t'});
    await tester.runAsync(ApiClient.instance.init);
    addTearDown(ApiClient.instance.logout);
  }

  testWidgets('送草稿時正在確認權限，這時換了帳本：不能記進新的帳本', (tester) async {
    await logIn(tester);
    final api = ApiClient.instance;
    await api.setActiveLedgerId('shared-a');
    final service = OfflineDraftService.instance;
    await service.bind(userId: 'u', ledgerId: 'shared-a');
    final draft = await service.save(payload: {'type': 'expense', 'amount': 1});
    final posted = <String?>[];
    ApiClient.testClientFactory = () => MockClient((request) async {
      if (request.url.path == '/api/ledgers') {
        // 回應還在路上時，使用者到「更多」換了帳本。
        await api.setActiveLedgerId('shared-b');
        await service.bindLedger('shared-b');
        return reply([
          for (final id in ['shared-a', 'shared-b'])
            {'id': id, 'name': id, 'isShared': true, 'role': 'editor'},
        ]);
      }
      if (request.method == 'POST') {
        posted.add(request.headers['x-ledger-id']);
        return reply({'id': 'new', 'inserted': true}, 201);
      }
      return reply({'error': 'not found'}, 404);
    });
    await service.submit(draft);
    expect(
      posted.where((ledger) => ledger != 'shared-a'),
      isEmpty,
      reason: '草稿屬於 shared-a',
    );
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('送到一半 App 被關掉，重開後離線改了金額再送：帳上要是改過的金額', (tester) async {
    await logIn(tester);
    // 送出途中 App 被系統關掉，伺服器其實已經記好 120 元。
    final ledger = <String, Map<String, dynamic>>{
      refOf(1): {'id': 'there', 'amount': 120},
    };
    await OfflineDraftStore.save('u', '', [
      draftOf(1, status: OfflineDraftStatus.sending),
    ]);
    final service = OfflineDraftService.instance;
    await service.bind(userId: '', ledgerId: '');
    await service.bind(userId: 'u', ledgerId: '');

    // 規則照 server/internal/transactions：同一個 clientRef 回第一次的那一筆。
    final server = FakeServer(
      on: (method, path, body) {
        if (method == 'POST' && path == '/api/transactions') {
          final old = ledger[body['clientRef']];
          if (old != null) {
            return reply({'id': old['id'], 'inserted': false}, 201);
          }
          ledger['${body['clientRef']}'] = {
            'id': 'n${ledger.length}',
            'amount': body['amount'],
          };
          return reply({'id': 'n', 'inserted': true}, 201);
        }
        if (method == 'PUT' && path == '/api/transactions/there') {
          ledger[refOf(1)]!['amount'] = body['amount'];
        }
        return null;
      },
    );
    ApiClient.testClientFactory = server.client;
    tester.view
      ..physicalSize = const Size(412, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: OfflineDraftsScreen()));
    await tester.pumpAndSettle();

    ConnectivityService.instance.isOnline.value = false;
    await tester.tap(find.text('山上的咖啡店'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('修改'));
    await tester.pumpAndSettle();
    await press(tester, '+30');
    await tester.tap(find.text('先存著'));
    await tester.pumpAndSettle();

    ConnectivityService.instance.isOnline.value = true;
    for (final draft in await service.list()) {
      await service.submit(draft);
    }
    await tester.pumpAndSettle();
    if ((await service.list()).isEmpty) {
      expect(
        jsonEncode([for (final row in ledger.values) row['amount']]),
        '[150]',
        reason: 'App 說已入帳，草稿也不見了，帳上卻是改之前的金額',
      );
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });
}
