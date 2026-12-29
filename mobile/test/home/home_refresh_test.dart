// 「帳目變了」只有一個來源，以及帳本的今天怎麼影響首頁。
import 'dart:io' show SocketException;

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/app.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/ledger_changes.dart';
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/screens/home/home_controller.dart';
import 'package:assetpilot/screens/home/home_data.dart';
import 'package:assetpilot/screens/home/home_widgets_sync.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../plugin_mocks.dart';
import 'fixture.dart';

const _window = Duration(milliseconds: 300);

void main() {
  late FakeHomeServer server;
  final api = ApiClient.instance;

  /// 帳本時區現在是台灣 2026/12/24 14:32，可以往後撥。
  void at(DateTime utc) => LedgerClock.overrideUtcNow = () => utc;

  void prepare(WidgetTester tester) {
    mockPlugins(tester);
    server = FakeHomeServer()..install();
    for (final path in ['/api/categories', '/api/accounts', '/api/recurring']) {
      server.others[path] = (request) =>
          request.method == 'GET' ? <Object>[] : {'id': 'x'};
    }
    server.others['/api/transactions'] = (request) => request.method == 'GET'
        ? {'data': <Object>[], 'totalPages': 0}
        : {'id': 'x', 'inserted': true};
    LedgerClock.reset();
    at(DateTime.utc(2026, 12, 24, 6, 32));
    addTearDown(() {
      LedgerClock.overrideUtcNow = null;
      LedgerClock.reset();
    });
  }

  Future<HomeController> open(
    WidgetTester tester, {
    void Function(HomeData data)? onCurrentLoaded,
  }) async {
    final home = HomeController(
      userId: 'demo',
      onCurrentLoaded: onCurrentLoaded,
    );
    addTearDown(home.dispose);
    await home.start();
    await tester.pump();
    return home;
  }

  int homeReads() => server.to('/api/home').length;

  testWidgets('寫入成功才通知；讀取、失敗、辨識收據與個人設定都不算', (tester) async {
    prepare(tester);
    final before = ledgerChanges.value;
    await api.accounts();
    await api.saveHomeLayout({'order': <String>[], 'hidden': <String>[]});
    server.others['/api/transactions/receipt-ocr'] = (_) => {'status': 'ok'};
    await api.receiptOcr(transactionId: 't', attachmentId: 'a');
    server.rejected['/api/budgets'] = 422;
    await expectLater(api.createBudget({}), throwsA(isA<ApiException>()));
    expect(ledgerChanges.value, before);
    // 伺服器出錯時可能其實已經存好，要重讀。
    server.rejected.clear();
    server.broken.add('/api/budgets');
    await expectLater(api.createBudget({}), throwsA(isA<ApiException>()));
    expect(ledgerChanges.value, before + 1);

    await api.createTransaction({'amount': 1});
    await api.createAccount({'name': '錢包'});
    await api.createRecurring({'amount': 1});
    expect(ledgerChanges.value, before + 4);
  });

  testWidgets('沒收到回應的寫入可能已經成功，也要重讀', (tester) async {
    prepare(tester);
    final before = ledgerChanges.value;
    server.others['/api/transactions'] = (_) =>
        throw const SocketException('連線中斷');
    await expectLater(
      api.createTransaction({'amount': 1}),
      throwsA(isA<ApiException>()),
    );
    expect(ledgerChanges.value, before + 1);
  });

  testWidgets('300 毫秒內改很多次，首頁只重讀一次', (tester) async {
    prepare(tester);
    await open(tester);
    expect(homeReads(), 1);
    for (var i = 0; i < 3; i++) {
      await api.createTransaction({'amount': i});
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(_window);
    await tester.pump();
    expect(homeReads(), 2);
    await tester.pump(const Duration(seconds: 2));
    expect(homeReads(), 2);
    await api.createTransaction({'amount': 9});
    await tester.pump(_window);
    expect(homeReads(), 3);
  });

  testWidgets('整個 App：記一筆之後首頁與清單各讀一次', (tester) async {
    prepare(tester);
    tester.view
      ..physicalSize = const Size(400, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: HomeShell(onLoggedOut: () {}),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(trKey('uiHomeRecentAll')).first);
    await tester.pumpAndSettle();
    final home = homeReads();
    // 底部的交易分頁與從首頁打開的清單，各是一份。這個月是空的，另外只要一筆的
    // 那次是問整本帳有沒有交易，不算。
    int listReads() => server
        .to('/api/transactions')
        .where((r) => r.url.queryParameters['limit'] != '1')
        .length;
    final lists = listReads();

    await api.createTransaction({'amount': 1});
    await tester.pump(_window);
    await tester.pumpAndSettle();
    expect(homeReads(), home + 1);
    expect(listReads(), lists + 2);
  });

  testWidgets('看過去的月份時改了帳，待處理與小工具也是新的', (tester) async {
    prepare(tester);
    final synced = <HomeData>[];
    final home = await open(tester, onCurrentLoaded: synced.add);
    home.shiftMonth(-1);
    await tester.pump();
    (server.home['todo'] as Map)['invoices'] = 1;
    await api.createTransaction({'amount': 1});
    await tester.pump(_window);
    await tester.pump();
    expect(home.data!.month, DateTime(2026, 11));
    expect(home.todo!.invoices, 1);
    expect(synced, hasLength(2));
    expect(synced.last.month, DateTime(2026, 12));
  });

  testWidgets('重開 App 之後還記得帳本的時區，登出就忘掉', (tester) async {
    prepare(tester);
    // 帳本在 UTC+13。
    await LedgerClock.learn({'today': '2026-12-24', 'hour': 19.53});
    LedgerClock.reset();
    // 選過帳本之後，個人帳本的識別碼會從空字串變成 personal:<使用者>。
    await api.setActiveLedgerId('personal:evan');
    await LedgerClock.restore();
    expect(LedgerClock.now(), DateTime(2026, 12, 24, 19, 32));

    await LedgerClock.forget();
    final saved = (await SharedPreferences.getInstance()).getKeys();
    expect(saved.where((key) => key.contains('ledgerClock')), isEmpty);
  });

  group('放到下個月再打開', () {
    void nextMonth() {
      at(DateTime.utc(2026, 12, 31, 20));
      server.home
        ..['today'] = '2027-01-01'
        ..['hour'] = 4.0
        ..['yearMonth'] = '2027-01';
    }

    testWidgets('沒有自己選月份的人到新的月份，只讀一次', (tester) async {
      prepare(tester);
      final home = await open(tester);
      nextMonth();
      LedgerClock.tick();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(home.data!.month, DateTime(2027));
      expect(homeReads(), 2);
    });

    testWidgets('自己選了月份的人留在原處，往後按得到上個月與本月', (tester) async {
      prepare(tester);
      final home = await open(tester);
      home.shiftMonth(-1);
      await tester.pump();
      nextMonth();
      LedgerClock.tick();
      await tester.pump();
      expect(home.month, DateTime(2026, 11));
      home.shiftMonth(1);
      expect(home.month, DateTime(2026, 12));
      expect(home.isCurrent, isFalse);
      home.shiftMonth(1);
      expect(home.isCurrent, isTrue);
      await tester.pump();
      expect(home.data!.month, DateTime(2027));
    });
  });

  testWidgets('桌面小工具只用個人帳本，月份用帳本時區', (tester) async {
    prepare(tester);
    FlutterSecureStorage.setMockInitialValues({
      'authCookie': 'authToken=test-only',
    });
    await api.init();
    at(DateTime.utc(2026, 12, 31, 20));
    // 帳本時區已經是 1 月 1 日，手機還在 12 月。
    server.home
      ..['today'] = '2027-01-01'
      ..['hour'] = 4.0
      ..['yearMonth'] = '2027-01';
    await api.setActiveLedgerId('shared');
    syncHomeWidgets(HomeData.fromJson(server.home));
    await tester.pump();
    expect(server.requests, isEmpty);

    await api.setActiveLedgerId('personal:evan');
    await open(tester, onCurrentLoaded: syncHomeWidgets);
    await tester.pump();
    expect(server.to('/api/budgets').last.url.query, 'yearMonth=2027-01');

    // 在任何一頁改了帳，小工具跟著更新一次。
    final before = server.to('/api/budgets').length;
    await api.createTransaction({'amount': 1});
    await tester.pump(_window);
    await tester.pump();
    expect(server.to('/api/budgets'), hasLength(before + 1));
  });
}
