import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/platform/platform_info.dart';
import 'package:assetpilot/screens/home/home_data.dart';
import 'package:assetpilot/screens/home/home_widgets_sync.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../plugin_mocks.dart';
import 'fixture.dart';

void main() {
  final api = ApiClient.instance;
  const channel = MethodChannel('assetpilot/widgets');

  for (final path in [
    '/api/stocks',
    '/api/budgets',
    '/api/categories',
    '/api/recurring',
    '/api/accounts',
  ]) {
    for (final signInAgain in [false, true]) {
      testWidgets(
        'old $path cannot restore widgets after logout, new login: $signInAgain',
        (tester) async {
          mockPlugins(tester);
          final server = FakeHomeServer()..install();
          server.others['/api/auth/logout'] = (_) => {'ok': true};
          FlutterSecureStorage.setMockInitialValues({
            'authCookie': 'authToken=account-a',
          });
          await api.init();
          PlatformInfo.override = AppPlatform.android;
          final calls = <String>[];
          final messenger = tester.binding.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            return null;
          });
          addTearDown(() async {
            await api.logout();
            PlatformInfo.override = null;
            messenger.setMockMethodCallHandler(channel, null);
          });

          final asked = Completer<void>();
          final release = Completer<void>();
          ApiClient.testClientFactory = () => MockClient((request) async {
            if (request.url.path == path && !asked.isCompleted) {
              asked.complete();
              await release.future;
            }
            return server.handle(request);
          });
          syncHomeWidgets(HomeData.fromJson(server.home));
          await asked.future;
          await api.logout();
          expect(calls, contains('clearDashboard'));
          // Keep the same default personal-ledger ID: a ledger-only check would pass.
          expect(api.activeLedgerId, '');
          if (signInAgain) {
            await http.runWithClient(
              () => api.exchangeAppAuthTicket('account-b'),
              () => MockClient(
                (_) async => http.Response(
                  '{}',
                  200,
                  headers: {'set-cookie': 'authToken=account-b; Path=/'},
                ),
              ),
            );
            expect(api.isLoggedIn, isTrue);
          }
          calls.clear();
          release.complete();
          await tester.pump();
          await tester.pump();
          expect(
            calls,
            isEmpty,
            reason: 'old financial data must stay cleared',
          );
        },
      );
    }
  }
}
