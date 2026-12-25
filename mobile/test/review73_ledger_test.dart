// 第 73 次審查：從帳戶點進交易清單、又在通知草稿那裡換了帳本。修好後應該通過。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/platform/notification_capture.dart';
import 'package:assetpilot/screens/accounts_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'accounts/fixture.dart';
import 'entry/notice_fixture.dart';

void main() {
  testWidgets('帳戶 → 看全部 → 通知草稿 → 換帳本，回到帳戶頁不能還是上一本帳', (tester) async {
    final server = AccountServer();
    server.override = (r) => switch (r.url.path) {
      '/api/ledgers' => reply([
        for (final (id, shared) in [('shared:1', true), ('personal:user-1', false)])
          {
            'id': id,
            'name': shared ? '家裡' : 'Personal',
            'isShared': shared,
            'isPersonal': !shared,
            'role': 'editor',
            'memberCount': shared ? 2 : 1,
          },
      ]),
      '/api/accounts' when r.headers['x-ledger-id'] == 'personal:user-1' =>
        reply([account('mine', '我的錢包', 'cash', 5)]),
      _ => null,
    };
    await show(tester, server, const AccountsScreen());
    await ApiClient.instance.setActiveLedgerId('shared:1');
    ledgerChanged();
    await wait(tester, 2);

    const channel = MethodChannel('assetpilot/notification_capture');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => null,
    );
    NotificationCapturePlatform.supported.value = true;
    NotificationCapturePlatform.snapshot.value =
        NotificationCaptureSnapshot.fromMap({
          'ownerId': noticeOwner,
          'drafts': [noticeDraft('a')],
        });
    addTearDown(() {
      NotificationCapturePlatform.supported.value = false;
      NotificationCapturePlatform.snapshot.value =
          const NotificationCaptureSnapshot();
    });

    await press(tester, find.text('薪轉戶').first);
    await press(tester, find.text('看全部'));
    await tester.tap(find.byTooltip('草稿，1 筆').first);
    await tester.pumpAndSettle();
    await press(tester, find.text('通知草稿').last);
    // 重新讀手機的草稿會拿到空的，放回去。
    NotificationCapturePlatform.snapshot.value =
        NotificationCaptureSnapshot.fromMap({
          'ownerId': noticeOwner,
          'drafts': [noticeDraft('a')],
        });
    await tester.pumpAndSettle();
    await press(tester, find.textContaining('個人帳本').first);
    await press(tester, find.bySemanticsLabel('切換到「個人帳本」'));
    expect(ApiClient.instance.activeLedgerId, 'personal:user-1');

    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    navigator.popUntil((route) => route.isFirst);
    await wait(tester, 3);
    expect(find.text('我的錢包'), findsOneWidget);
    expect(find.text('薪轉戶'), findsNothing, reason: '這是「家裡」的帳戶，＋ 記的卻是個人帳本');
  });
}
