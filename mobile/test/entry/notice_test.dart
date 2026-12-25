// 通知擷取：同意以前什麼都不送，說明一條都不能少；草稿一筆只做一個決定。
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/screens/notification_capture_screens.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/tx_fixture.dart' show reply;
import 'notice_fixture.dart';

void main() {
  late NoticePhone phone;

  Future<void> open(WidgetTester tester, Widget page) async {
    tester.view
      ..physicalSize = const Size(393, 2600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await phone.install(tester);
    await tester.pumpWidget(MaterialApp(home: page));
    await tester.pumpAndSettle();
  }

  const settings = NotificationCaptureSettingsScreen(ownerId: noticeOwner);
  bool isOn(WidgetTester tester) =>
      tester.widget<ApSwitchRow>(find.byType(ApSwitchRow)).value;

  setUp(() => phone = NoticePhone());

  testWidgets('說明、步驟和來源的文字都在', (tester) async {
    await open(tester, settings);
    for (final title in ['會分享哪些內容', '行動支付', '銀行']) {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }
    for (final text in [
      trKey('notificationCaptureEnable'),
      trKey('notificationCaptureEnableHint'),
      trKey('notificationCaptureService'),
      trKey('notificationCaptureConsentBody', {
        'service': 'https://api.example.com',
        'model': 'small-model',
      }),
      trKey('notificationCaptureRecent'),
      trKey('notificationCaptureNoRecent'),
      trKey('notificationCaptureSetup'),
      trKey('notificationCaptureStepTrigger'),
      trKey('notificationCaptureStepAction'),
      trKey('notificationCaptureStepInput'),
      trKey('notificationCaptureStepRun'),
      trKey('notificationCaptureOpenShortcuts'),
      trKey('notificationCaptureNoIosSource'),
      trKey('notificationCaptureUnverified'),
    ]) {
      expect(find.textContaining(text), findsAtLeast(1), reason: text);
    }
  });

  testWidgets('按下同意才會要授權；取消就維持關閉', (tester) async {
    await open(tester, settings);
    await tester.tap(find.byType(ApSwitchRow));
    await tester.pumpAndSettle();
    expect(find.text('允許分享消費通知？'), findsOneWidget);
    expect(find.textContaining('small-model 模型辨識'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(phone.calls, isEmpty);
    expect(isOn(tester), isFalse);

    await tester.tap(find.byType(ApSwitchRow));
    await tester.pumpAndSettle();
    await tester.tap(find.text('同意並啟用'));
    await tester.pumpAndSettle();
    expect(phone.calls, ['server PUT', 'phone enable']);
    expect(phone.enabled!['token'], 'grant-1');
    expect(isOn(tester), isTrue);

    await tester.tap(find.byType(ApSwitchRow));
    await tester.pumpAndSettle();
    expect(phone.calls.skip(2), ['phone disable', 'server DELETE']);
    expect(isOn(tester), isFalse);
  });

  testWidgets('沒有開啟成功時說出伺服器給的原因，開關維持關閉', (tester) async {
    phone.grant = reply({
      'code': 'consent_required',
      'error': '辨識服務已變更，請重新查看並同意。',
    }, 409);
    await open(tester, settings);
    await tester.tap(find.byType(ApSwitchRow));
    await tester.pumpAndSettle();
    await tester.tap(find.text('同意並啟用'));
    await tester.pumpAndSettle();
    expect(find.text('辨識服務已變更，請重新查看並同意。'), findsOneWidget);
    expect(phone.calls, ['server PUT']);
    expect(isOn(tester), isFalse);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('連不上時不說是管理員沒有開放，再試一次就好', (tester) async {
    phone.config = null;
    await open(tester, settings);
    expect(find.text(trKey('notificationCaptureUnavailable')), findsNothing);
    expect(find.textContaining('讀不到辨識服務的設定'), findsOneWidget);
    phone.config = noticeConfig(available: false);
    await tester.tap(find.text('再試一次'));
    await tester.pumpAndSettle();
    expect(find.text(trKey('notificationCaptureUnavailable')), findsOneWidget);
  });

  testWidgets('草稿：能決定的排前面，等辨識的只能捨棄，刪除前說是哪一筆', (tester) async {
    phone.drafts = [
      noticeDraft(
        'a',
        merchant: null,
        source: '國泰世華',
        status: 'queued',
        amount: null,
      ),
      noticeDraft('b'),
      noticeDraft('c', merchant: '高鐵', status: 'review', amount: null),
    ];
    await open(tester, NotificationDraftsScreen(onPosted: () {}));
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('巷口小吃'), lessThan(top('高鐵')));
    expect(top('高鐵'), lessThan(top('國泰世華')));
    expect(find.text('看過再入帳'), findsOneWidget);
    expect(find.text('補上資料'), findsOneWidget);
    await tester.tap(find.byTooltip('捨棄通知草稿').first);
    await tester.pumpAndSettle();
    expect(find.textContaining(r'巷口小吃 · NT$185'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(phone.calls, isEmpty);
  });
}
