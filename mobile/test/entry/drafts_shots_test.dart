// 離線草稿的各種樣子。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/offline/offline_draft_core.dart';
import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/offline/offline_draft_store.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/drafts/draft_edit_screen.dart';
import 'package:assetpilot/screens/offline_drafts_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../add/add_harness.dart';
import '../ui/shots.dart';
import 'drafts_fixture.dart';
import 'login_shots_test.dart' show large, sideways, wide;
import 'more_fixture.dart' show morePage;

const _light = Brightness.light;
const _dark = Brightness.dark;

void main() {
  setUpAdd();
  setUpDrafts();

  Future<void> draw(
    WidgetTester tester,
    String name,
    List<OfflineDraft> drafts,
    List<(Device, Brightness, double)> looks, {
    Future<void> Function()? act,
  }) async {
    ApiClient.testClientFactory = FakeServer().client;
    await putDrafts(drafts);
    for (final (device, look, scale) in looks) {
      await shoot(
        tester,
        name,
        device,
        OfflineDraftsScreen(key: UniqueKey()),
        brightness: look,
        textScale: scale,
        act: () async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          await act?.call();
        },
      );
    }
  }

  testWidgets('各種都有', (tester) async {
    await draw(tester, 'drafts', mixedDrafts(), [
      (Device.iphone, _light, 1),
      (Device.android, _dark, 1),
      (Device.narrow, _light, 1),
      (Device.narrow, _light, 2),
      (large, _light, 1),
      (Device.tablet, _light, 1),
      (wide, _dark, 1),
      (sideways, _light, 1),
    ]);
  });

  testWidgets('二十筆、沒有網路、空的、只能看', (tester) async {
    await draw(tester, 'drafts-20', twentyDrafts(), [
      (Device.iphone, _light, 1),
      (Device.android, _light, 1),
    ]);
    ConnectivityService.instance.isOnline.value = false;
    await draw(
      tester,
      'drafts-offline',
      [draftOf(1)],
      [(Device.iphone, _light, 1), (Device.android, _dark, 1)],
    );
    ConnectivityService.instance.isOnline.value = true;
    await draw(tester, 'drafts-empty', [], [(Device.iphone, _light, 1)]);
    await ApiClient.instance.setActiveLedgerId('', readOnly: true);
    await draw(tester, 'drafts-viewer', mixedDrafts(), [
      (Device.android, _light, 1),
    ]);
  });

  testWidgets('一筆的內容、刪除、全部送出', (tester) async {
    const looks = [
      (Device.iphone, _light, 1.0),
      (Device.android, _dark, 1.0),
      (Device.narrow, _light, 2.0),
    ];
    await draw(
      tester,
      'drafts-one',
      [
        draftOf(1, photos: ['a.enc', 'b.enc']),
      ],
      looks,
      act: () async {
        await tester.tap(find.text('山上的咖啡店'));
        await tester.pumpAndSettle();
      },
    );
    await draw(
      tester,
      'drafts-delete',
      [mixedDrafts()[1]],
      looks,
      act: () async {
        await tester.ensureVisible(find.text('刪除'));
        await tester.pump();
        await tester.tap(find.text('刪除'));
        await tester.pumpAndSettle();
      },
    );
    await draw(
      tester,
      'drafts-all',
      mixedDrafts(),
      looks.take(2).toList(),
      act: () async {
        await tester.tap(find.text('全部送出'));
        await tester.pumpAndSettle();
      },
    );
  });

  testWidgets('其他帳本的、帳本已經不在的、伺服器還沒更新的首頁', (tester) async {
    SharedPreferences.setMockInitialValues({'authCookie': 'authToken=t'});
    final api = ApiClient.instance;
    await tester.runAsync(api.init);
    addTearDown(api.logout);
    Future<void> learn(List<String> ids) async {
      ApiClient.testClientFactory = FakeServer(
        on: (_, path, _) => path == '/api/ledgers'
            ? reply([
                {'id': 'personal:u', 'isPersonal': true},
                for (final id in ids) {'id': id, 'name': id, 'role': 'editor'},
              ])
            : path == '/api/home' || path == '/api/net-worth'
            ? reply('Not Found', 404)
            : null,
      ).client;
      await api.ledgers();
    }

    Future<void> put(String ledger, List<OfflineDraft> drafts) =>
        OfflineDraftStore.save('u', ledger, [
          for (final draft in drafts)
            OfflineDraft.fromJson({...draft.toJson(), 'ledgerId': ledger})!,
        ]);
    await learn(['我們家', '環島基金']);
    await put('', [draftOf(1)]);
    await put('我們家', [
      draftOf(2, payload: {'note': '全聯買菜', 'amount': 860}),
      draftOf(3, kind: OfflineDraftKind.transfer),
    ]);
    await put('環島基金', [
      draftOf(4, payload: {'note': '民宿訂金', 'amount': 3200}),
    ]);
    await learn(['環島基金']);
    await OfflineDraftService.instance.refreshCount();
    for (final (device, look, scale) in [
      (Device.iphone, _light, 1.0),
      (Device.android, _dark, 1.0),
      (Device.narrow, _light, 2.0),
      (Device.tablet, _light, 1.0),
    ]) {
      for (final (name, page) in [
        ('drafts-other', const OfflineDraftsScreen()),
        ('drafts-more', morePage()),
        ('old-server-home', const DashboardScreen(preferenceUserId: 'demo')),
      ]) {
        await shoot(
          tester,
          name,
          device,
          KeyedSubtree(key: UniqueKey(), child: page),
          brightness: look,
          textScale: scale,
          act: () async {
            await tester.pump();
            await tester.pump(const Duration(seconds: 1));
          },
        );
      }
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('改好再送', (tester) async {
    ApiClient.testClientFactory = FakeServer().client;
    final broken = draftOf(
      1,
      payload: {'categoryId': '不見了'},
      status: OfflineDraftStatus.failed,
      attempts: 1,
      error: '分類不存在',
      photos: ['a.enc', 'b.enc'],
    );
    for (final (name, draft, device, look, scale) in [
      ('draft-edit', broken, Device.iphone, _light, 1.0),
      ('draft-edit', broken, Device.android, _dark, 1.0),
      ('draft-edit', broken, Device.narrow, _light, 2.0),
      ('draft-edit', broken, sideways, _light, 1.0),
      ('draft-edit', broken, Device.tablet, _light, 1.0),
      (
        'draft-edit-transfer',
        draftOf(2, kind: OfflineDraftKind.transfer),
        Device.iphone,
        _light,
        1.0,
      ),
    ]) {
      await shoot(
        tester,
        name,
        device,
        DraftEditScreen(key: UniqueKey(), draft: draft),
        brightness: look,
        textScale: scale,
        act: () => tester.pump(const Duration(milliseconds: 300)),
      );
    }
  });
}
