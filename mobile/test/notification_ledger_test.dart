// 通知說的是個人帳本。正在看共用帳本時點通知，要先換回來並說一聲。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/accounts_screen.dart';
import 'package:assetpilot/screens/budgets_screen.dart';
import 'package:assetpilot/screens/settings/phone_notifications_screen.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'link_fixture.dart';

/// 手機存不了選了哪一本帳。
class _BrokenStore extends InMemorySharedPreferencesStore {
  _BrokenStore() : super.empty();

  @override
  Future<bool> remove(String key) => throw StateError('disk full');
}

void main() {
  testWidgets('從共用帳本點通知', (tester) async {
    final app = LinkedApp(tester);
    final api = ApiClient.instance;
    await app.open(ledger: 'family');
    expect(api.activeLedgerId, 'family');

    // 通知設定和帳本無關，不用換。
    await app.tap('notifications');
    expect(find.byType(PhoneNotificationsScreen), findsOneWidget);
    expect(api.activeLedgerId, 'family');
    await app.back();

    app.server.requests.clear();
    await app.tap('accounts');
    expect(find.byType(AccountsScreen), findsOneWidget);
    expect(api.isPersonalLedger, isTrue);
    expect(find.text('現在用「個人帳本」記帳'), findsOneWidget);
    expect(app.server.to('/api/accounts'), isNotEmpty);
    for (final request in app.server.to('/api/accounts')) {
      expect('${request.url}${request.headers}', isNot(contains('family')));
    }
    await app.back();

    // 已經在個人帳本，就不用再說。
    await tester.pump(const Duration(seconds: 6));
    await app.settle();
    await app.tap('budget');
    expect(find.byType(BudgetsScreen), findsOneWidget);
    expect(find.text('現在用「個人帳本」記帳'), findsNothing);
    await app.back();

    // 沒有網路也換得過去，不會停在共用帳本的頁面。
    await api.setActiveLedgerId('family');
    app.server.down = true;
    await app.tap('budget');
    expect(find.byType(BudgetsScreen), findsOneWidget);
    expect(api.isPersonalLedger, isTrue);
    await app.back();
    app.server.down = false;

    // 真的換不過去：說清楚，不打開頁面。
    await api.setActiveLedgerId('family');
    await app.settle();
    final store = SharedPreferencesStorePlatform.instance;
    SharedPreferencesStorePlatform.instance = _BrokenStore();
    addTearDown(() => SharedPreferencesStorePlatform.instance = store);
    await app.tap('accounts');
    expect(app.navigator.canPop(), isFalse);
    expect(find.text('沒有換到「個人帳本」，所以沒有打開通知的頁面'), findsOneWidget);
    expect(api.activeLedgerId, 'family', reason: '畫面還是家裡的，請求也要是');
    SharedPreferencesStorePlatform.instance = store;
  });
}
