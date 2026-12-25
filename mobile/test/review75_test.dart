// 第 75 次審查：每個測試證明一個問題，修好後應該全部通過。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'add/add_harness.dart' show setUpAdd;
import 'entry/drafts_fixture.dart' show setUpDrafts;
import 'home/fixture.dart';

void main() {
  group('草稿', () {
    setUpAdd();
    setUpDrafts();

    testWidgets('共用帳本在別的裝置刪掉了：還沒送出的草稿不能無聲無息地不見', (tester) async {
      SharedPreferences.setMockInitialValues({'authCookie': 'authToken=t'});
      await tester.runAsync(ApiClient.instance.init);
      addTearDown(ApiClient.instance.logout);
      final api = ApiClient.instance;
      final service = OfflineDraftService.instance;
      await api.setActiveLedgerId('shared-a');
      await service.bind(userId: 'u', ledgerId: 'shared-a');
      await service.save(payload: {'type': 'expense', 'amount': 1});
      expect(service.pendingCount.value, 1);

      // 帳本已經不在清單裡，App 退回個人帳本，和重新打開 App 時相同。
      ApiClient.testClientFactory = () => MockClient(
        (_) async => reply([
          {'id': 'personal:u', 'isPersonal': true, 'role': 'owner'},
        ]),
      );
      await api.resetMissingActiveLedger('shared-a', await api.ledgers());
      await service.bindLedger(api.activeLedgerId);
      expect(api.activeLedgerId, '');
      expect(
        service.pendingCount.value,
        1,
        reason: '草稿還存在手機裡，但是再也沒有一頁看得到，也沒有說過沒送出',
      );
    });
  });

  testWidgets('新的 App 連到還沒更新的 v7.0.1 伺服器：首頁要看得到收支，或說明伺服器要先更新', (
    tester,
  ) async {
    final server = FakeHomeServer()..install();
    // v7.0.1 沒有這兩支，只有 /api/dashboard。
    server.rejected.addAll({'/api/home': 404, '/api/net-worth': 404});
    await ApiClient.instance.setActiveLedgerId('personal:test');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: const DashboardScreen(preferenceUserId: 'demo'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      server.to('/api/dashboard').isNotEmpty ||
          find
              .textContaining('伺服器', findRichText: true)
              .evaluate()
              .isNotEmpty,
      isTrue,
      reason: '整個首頁只有「讀不到首頁」和「再試一次」，再試幾次都一樣',
    );
    await tester.pump(const Duration(seconds: 10));
  });
}
