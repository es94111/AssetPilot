// 第 73 次審查：存好之後其他頁面要跟著變、換人換帳本時的時區與登入。
// 每個測試證明一個問題，修好後應該全部通過。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/ledger_changes.dart';
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/screens/accounts/accounts_store.dart';
import 'package:assetpilot/screens/accounts/repay_result.dart';
import 'package:assetpilot/screens/accounts_screen.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'accounts/fixture.dart';
import 'plugin_mocks.dart';

void main() {
  final save = find.byKey(const ValueKey('account-save'));

  testWidgets('新增帳戶收到 504、查到其實有存好：帳戶清單要看得到新的帳戶', (tester) async {
    final server = AccountServer()..loseReply.add('POST /api/accounts');
    await show(tester, server, const AccountsScreen());
    await tester.tap(find.byTooltip('新增帳戶').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, '旅遊基金');
    await press(tester, save);
    await wait(tester);
    expect(server.accounts.where((a) => a['name'] == '旅遊基金'), hasLength(1));
    expect(save, findsNothing, reason: '已經說存好並關閉表單');
    expect(find.text('旅遊基金'), findsOneWidget, reason: '清單還是舊的，會以為沒有存到');
  });

  testWidgets('還款收到 504、查到其實有記好：欠款要變少，不能還是原本的數字', (tester) async {
    final server = AccountServer()
      ..loseReply.add('POST /api/accounts/credit-card-repayment');
    await show(
      tester,
      server,
      const AccountsScreen(),
      size: const Size(420, 1100),
    );
    expect(find.text('12,450'), findsWidgets);
    await tester.tap(find.text('還款').first);
    await tester.pumpAndSettle();
    for (final key in '5000'.split('')) {
      await tester.tap(find.text(key).last);
      await tester.pump();
    }
    final before = ledgerChanges.value;
    await press(tester, find.byKey(const ValueKey('add-save')));
    await wait(tester);
    expect(find.byType(RepayResult), findsOneWidget);
    expect(server.byId('card')['balance'], isNot(-12450));
    expect(
      ledgerChanges.value,
      greaterThan(before),
      reason: '沒有通知其他頁，首頁和帳戶還寫著舊的欠款，會再還一次',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('新增帳戶沒收到回應又改了名稱：帳上只能有一個，而且是後來的名稱', (tester) async {
    final server = AccountServer();
    await show(tester, server, const AccountsScreen());
    await tester.tap(find.byTooltip('新增帳戶').first);
    await tester.pumpAndSettle();
    final name = find.byType(EditableText).first;
    server.override = (r) =>
        r.method == 'POST' ? reply({'error': 'timeout'}, 504) : null;
    await tester.enterText(name, '旅遊基金');
    await press(tester, save);
    await wait(tester);
    // 伺服器這時才做完第一次的新增。
    server
      ..override = null
      ..apply(server.to('POST', '/api/accounts').first);
    await tester.enterText(name, '日本旅遊');
    await press(tester, save);
    await wait(tester, 3);
    expect(
      [
        for (final a in server.accounts)
          if (const ['旅遊基金', '日本旅遊'].contains(a['name'])) a['name'],
      ],
      ['日本旅遊'],
    );
  });

  // ── 時區 ─────────────────────────────────────────────────────

  /// `/api/home` 的今天與現在幾點，[hours] 是那本帳的時差。
  Map<String, Object> homeAt(int hours) {
    final now = LedgerClock.overrideUtcNow!().add(Duration(hours: hours));
    return {'today': LedgerDate.ymd(now), 'hour': now.hour + now.minute / 60};
  }

  testWidgets('帳戶頁讀到一半換帳本：不能把上一本的時區記到新的帳本', (tester) async {
    final server = AccountServer();
    await server.install();
    // 台北已經是 12/25，紐約還是 12/24。共用帳本各有自己的時區。
    LedgerClock.overrideUtcNow = () => DateTime.utc(2026, 12, 24, 17);
    server.override = (r) => r.url.path != '/api/home'
        ? null
        : reply({
            ...homeAt(r.headers['x-ledger-id'] == 'shared:ny' ? -5 : 8),
            'netWorth': server.netWorth,
          });
    final slow = Completer<void>();
    final normal = ApiClient.testClientFactory!;
    ApiClient.testClientFactory = () => _Slow(normal(), slow.future);
    final store = AccountsStore();
    final reading = store.load();
    await tester.pump();
    ApiClient.testClientFactory = normal;
    // 換帳本時主畫面會把舊的頁面整個換掉。
    await ApiClient.instance.setActiveLedgerId('shared:ny');
    store.dispose();
    await LedgerClock.refresh();
    expect(LedgerClock.today(), DateTime(2026, 12, 24));
    slow.complete();
    await reading;
    await tester.pump(const Duration(seconds: 1));
    expect(
      LedgerClock.today(),
      DateTime(2026, 12, 24),
      reason: '上一本帳比較慢的回應，把這本帳的今天改成別的時區',
    );
  });

  // ── 登入 ─────────────────────────────────────────────────────

  testWidgets('上一次登入比較慢的 401，不能把剛登入的人登出', (tester) async {
    // 自己準備假的外掛。整套分份執行時，這一題前面可能沒有別的測試先準備好，
    // 真的外掛在測試裡不會回答，會一直等到逾時。
    mockPlugins(tester);
    FlutterSecureStorage.setMockInitialValues({'authCookie': 'authToken=old'});
    final api = ApiClient.instance;
    await tester.runAsync(api.init);
    final late = Completer<void>();
    ApiClient.testClientFactory = () => _Client((request) async {
      if (request.url.path == '/api/home') await late.future;
      return reply({'error': '請先登入'}, 401);
    });
    addTearDown(() => ApiClient.testClientFactory = null);
    final slow = api.home().then<Object?>((v) => v, onError: (Object e) => e);
    await api.accounts().then<Object?>((v) => v, onError: (Object e) => e);
    expect(api.isLoggedIn, isFalse);
    await http.runWithClient(
      () => api.exchangeAppAuthTicket('ticket', deviceNonce: 'n'),
      () => _Client(
        (request) async => http.Response(
          '{}',
          200,
          headers: {'set-cookie': 'authToken=new; Path=/; HttpOnly'},
        ),
      ),
    );
    expect(api.isLoggedIn, isTrue);
    late.complete();
    await slow;
    expect(api.isLoggedIn, isTrue, reason: '那個 401 說的是舊的登入');
  });
}

class _Client extends http.BaseClient {
  _Client(this.answer);

  final Future<http.Response> Function(http.BaseRequest request) answer;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final r = await answer(request);
    return http.StreamedResponse(
      Stream.value(r.bodyBytes),
      r.statusCode,
      headers: r.headers,
      request: request,
    );
  }
}

/// 伺服器已經回答，但回應晚一點才到。
class _Slow extends http.BaseClient {
  _Slow(this.inner, this.wait);

  final http.Client inner;
  final Future<void> wait;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final answer = await inner.send(request);
    await wait;
    return answer;
  }
}
