// 什麼時候重讀邀請：換分頁或切回 App 時距上次超過一分鐘，以及恢復連線。不會一直問。
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/screens/settings/invite_card.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../link_fixture.dart';
import 'invite_answers.dart';

void main() {
  testWidgets('換分頁、切回 App、恢復連線會重讀，一分鐘內不重複問', (tester) async {
    var now = DateTime.utc(2026, 12, 24, 6, 32);
    LedgerClock.overrideUtcNow = () => now;
    addTearDown(() => LedgerClock.overrideUtcNow = null);
    final app = LinkedApp(tester), server = app.server;
    await app.open(login: true);

    /// 從上次問到現在，又讀了幾次。
    int reads() {
      final count = server.to('/api/ledgers/invitations').length;
      server.requests.clear();
      return count;
    }

    void pass(Duration time) => now = now.add(time);
    Future<void> section(String name) async {
      await tester.tap(find.text(name).last);
      await app.settle();
    }

    void leave() => [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    Future<void> comeBack() async {
      [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ].forEach(tester.binding.handleAppLifecycleStateChanged);
      await app.settle();
    }

    expect(reads(), 1);

    // 換分頁。
    await section('更多');
    await section('首頁');
    expect(reads(), 0, reason: '一分鐘內問過了');
    pass(const Duration(seconds: 61));
    await section('更多');
    expect(reads(), 1);
    await section('首頁');
    expect(reads(), 0);

    // 切回 App：這段時間寄來的邀請，不用自己下拉就看得到。
    leave();
    await comeBack();
    expect(reads(), 0);
    server.invites = [inviteRow()];
    leave();
    pass(const Duration(minutes: 5));
    await comeBack();
    expect(reads(), 1);
    expect(find.byType(InviteCard), findsOneWidget);

    // 恢復連線時馬上讀，不管上次是什麼時候。
    server.joins = [joinRow()];
    ConnectivityService.instance.isOnline.value = false;
    await app.settle();
    expect(reads(), 0);
    ConnectivityService.instance.isOnline.value = true;
    await app.settle();
    expect(reads(), 1);

    // 「有人加入」看過以後先留著，離開 App 再回來才不見。
    final joined = find.text('小美 加入「我們家」了');
    await tester.pump(const Duration(seconds: 4));
    expect(joined, findsOneWidget);
    leave();
    await comeBack();
    expect(joined, findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });
}
