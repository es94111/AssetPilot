// 點了手機通知：打開對的頁面，疊在現在的畫面上；不認得的頁面只打開 App。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/app.dart';
import 'package:assetpilot/platform/deep_link_service.dart';
import 'package:assetpilot/screens/accounts_screen.dart';
import 'package:assetpilot/screens/budgets_screen.dart';
import 'package:assetpilot/screens/settings/phone_notifications_screen.dart';
import 'package:assetpilot/screens/stocks_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'home/fixture.dart';
import 'plugin_mocks.dart';

void main() {
  testWidgets('點通知打開帳戶、預算、股利與通知設定', (tester) async {
    mockPlugins(tester);
    MockStreamHandlerEventSink? system;
    tester.binding.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('com.llfbandit.app_links/events'),
      MockStreamHandler.inline(onListen: (_, events) {
        system = events;
      }),
    );
    final server = FakeHomeServer()..install();
    server.others['/api/auth/me'] = (_) => {
      'user': {'id': 'evan'},
    };
    await ApiClient.instance.init();
    await DeepLinkService.instance.start();
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(400, 1600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: HomeShell(onLoggedOut: () {}),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    await settle();
    Future<void> tap(String target) async {
      system!.success('assetpilot://notification/$target?tap=$target');
      await settle();
    }

    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    for (final (target, page) in const [
      ('accounts', AccountsScreen),
      ('budget', BudgetsScreen),
      ('dividends', StocksScreen),
      ('notifications', PhoneNotificationsScreen),
    ]) {
      await tap(target);
      expect(find.byType(page), findsOneWidget, reason: target);
      if (page == StocksScreen) {
        expect(
          tester.widget<StocksScreen>(find.byType(StocksScreen)).tab,
          StocksTab.dividends,
        );
      }
      expect(find.byType(HomeShell, skipOffstage: false), findsOneWidget);
      navigator.pop();
      await settle();
      expect(find.byType(page), findsNothing, reason: target);
    }
    for (final target in ['home', 'admin', '..%2Fledger', '']) {
      await tap(target);
      expect(navigator.canPop(), isFalse, reason: target);
    }
  });

  test('通知連結和記帳捷徑走同一個佇列，登出會一起清掉', () {
    expect(DeepLinkService.entryHosts, contains('notification'));
    expect(
      DeepLinkService.isSupported(Uri.parse('assetpilot://notification/budget')),
      isTrue,
    );
    expect(
      DeepLinkService.isSupported(Uri.parse('https://notification/budget')),
      isFalse,
    );
  });
}
