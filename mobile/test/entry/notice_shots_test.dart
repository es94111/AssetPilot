// 通知擷取的設定與草稿。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
// 這個功能只有 iPhone 有，另外畫深色與大字。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/notification_capture_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart';
import 'login_shots_test.dart' show sideways, wide;
import 'notice_fixture.dart';

void main() {
  const looks = [
    (Device.iphone, Brightness.light, 1.0),
    (Device.iphone, Brightness.dark, 1.0),
    (Device.se, Brightness.light, 2.0),
  ];

  Future<void> draw(
    WidgetTester tester,
    String name,
    Widget page,
    List<(Device, Brightness, double)> looks, {
    List<String> taps = const [],
  }) async {
    for (final (device, look, scale) in looks) {
      await shoot(
        tester,
        name,
        device,
        KeyedSubtree(key: UniqueKey(), child: page),
        brightness: look,
        textScale: scale,
        act: () async {
          await tester.pumpAndSettle();
          for (final text in taps) {
            await tester.scrollUntilVisible(
              find.text(text),
              200,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.pumpAndSettle();
            await tester.tap(find.text(text));
            await tester.pumpAndSettle();
          }
        },
      );
    }
  }

  testWidgets('設定', (tester) async {
    const page = NotificationCaptureSettingsScreen(ownerId: noticeOwner);
    final phone = NoticePhone()
      ..revision = 'r1'
      ..lastStatus = 'ready'
      ..lastReceivedAt = '2026-12-24T04:18:00Z';
    await phone.install(tester);
    await draw(tester, 'notice-settings', page, [
      ...looks,
      (Device.tablet, Brightness.light, 1),
      (wide, Brightness.dark, 1),
      (sideways, Brightness.light, 1),
    ]);
    await draw(
      tester,
      'notice-sources',
      page,
      looks.take(2).toList(),
      taps: ['行動支付', '銀行'],
    );
    phone.revision = null;
    await draw(tester, 'notice-consent', page, looks, taps: ['接收消費通知']);
    phone.config = null;
    await draw(tester, 'notice-offline', page, looks.take(1).toList());
  });

  testWidgets('草稿', (tester) async {
    final page = NotificationDraftsScreen(onPosted: () {});
    final phone = NoticePhone()
      ..revision = 'r1'
      ..drafts = [
        noticeDraft('a', duplicate: true),
        noticeDraft('b', source: '國泰世華', merchant: '台灣高鐵左營站售票', amount: '1490'),
        noticeDraft('c', merchant: null, status: 'review', amount: null),
        noticeDraft('d', merchant: null, status: 'queued', amount: null),
      ];
    await phone.install(tester);
    await draw(tester, 'notice-drafts', page, [
      ...looks,
      (Device.tablet, Brightness.light, 1),
      (sideways, Brightness.dark, 1),
    ]);
    await tester.runAsync(() => ApiClient.instance.setActiveLedgerId('family'));
    await draw(tester, 'notice-drafts-family', page, looks.take(1).toList());
    await tester.runAsync(() => ApiClient.instance.setActiveLedgerId(''));
    phone.drafts = [];
    await draw(tester, 'notice-drafts-empty', page, looks.take(1).toList());
  });
}
