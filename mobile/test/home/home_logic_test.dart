// 首頁的規則：大數字、讀資料、版面。
import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/home_preferences.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/offline/home_cache.dart';
import 'package:assetpilot/screens/home/headline.dart';
import 'package:assetpilot/screens/home/home_controller.dart';
import 'package:assetpilot/screens/home/home_data.dart';
import 'package:assetpilot/ui/money_format.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'fixture.dart';

String _note(HomeHeadline h) => h.note.map((part) => part.text).join();

Json _budget(num total, num fixedLeft, num left, [num? perDay]) => {
  'total': total,
  'fixedLeft': fixedLeft,
  'left': left,
  'perDay': perDay,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('大數字', () {
    HomeHeadline headline(
      Json change, {
      String from = 'home',
      bool hidden = false,
      bool readOnly = false,
    }) => homeHeadline(
      HomeData.fromJson({...demo(from), ...change}),
      hidden: hidden,
      readOnly: readOnly,
    );

    test('有預算：還能花', () {
      final h = headline({});
      expect((h.label, h.value), ('12 月還能花', 8563));
      expect(_note(h), '平均每天約 1,070，還有 8 天');
      expect(
        [
          for (final n in h.note)
            if (n.strong) n.text,
        ],
        ['1,070', '8'],
      );
      expect(h.link, isNull);
    });

    test('剛好花完還是「還能花 0」', () {
      final h = headline({'budget': _budget(36437, 1200, 0, 0)});
      expect((h.label, h.value), ('12 月還能花', 0));
    });

    test('扣掉固定支出才會超出', () {
      final h = headline({'budget': _budget(36000, 1200, -437)});
      expect((h.label, h.value), (trKey('uiRouteWillOverTitle'), 437));
      expect(h.link, HomeNoteLink.categories);
    });

    test('已經超出：不是負數，也不把固定支出算進去', () {
      final h = headline({
        'expense': 48737,
        'budget': _budget(45000, 1200, -4937),
      });
      expect((h.label, h.value), (trKey('uiRouteOverTitle'), 3737));
      expect(h.link, HomeNoteLink.categories);
    });

    test('沒有預算：本月結餘；唯讀帳本不能去設定', () {
      final h = headline({'budget': null});
      expect((h.label, h.value), (trKey('uiRouteBalance'), 33263));
      expect(h.link, HomeNoteLink.budget);
      // 檢視者不能設定預算，也不能記帳，不叫他去做。
      final viewer = headline({'budget': null}, readOnly: true);
      expect(viewer.link, isNull);
      expect(_note(viewer), trKey('uiRouteSoFar'));
    });

    test('一筆都沒有', () {
      final h = headline({'budget': null, 'income': 0, 'expense': 0, 'net': 0});
      expect(_note(h), trKey('uiRouteFirstEntry'));
      expect(h.link, isNull);
      final viewer = headline({
        'budget': null,
        'income': 0,
        'expense': 0,
        'net': 0,
      }, readOnly: true);
      expect(_note(viewer), trKey('uiRouteNoEntry'));
    });

    test('隔很久才回來：不當成新的人，也不叫他記第一筆', () {
      Json nothing(bool? started) => {
        ...demo('home'),
        'started': ?started,
        'budget': null,
        'income': 0,
        'expense': 0,
        'net': 0,
        'previous': {'through': '2026-11-24', 'income': 0, 'expense': 0},
        'recent': <Object>[],
        'upcoming': {'days': 7, 'expense': 0, 'income': 0, 'items': <Object>[]},
        'netWorth': <String, Object>{},
      };
      expect(HomeData.fromJson(nothing(false)).fresh, isTrue);
      final back = HomeData.fromJson(nothing(true));
      expect(back.fresh, isFalse);
      expect(_note(homeHeadline(back)), trKey('uiRouteNoEntry'));
      // 舊的伺服器沒有這一項，照原本的規則。
      expect(HomeData.fromJson(nothing(null)).fresh, isTrue);
    });

    test('過去的月份看結餘，和預算比多或少', () {
      final under = headline({}, from: 'past');
      expect((under.label, under.value), ('11 月結餘', 49101));
      expect(_note(under), trKey('uiRoutePastUnder', {'amount': '11,236'}));
      final over = headline({'expense': 45100}, from: 'past');
      expect(_note(over), trKey('uiRoutePastOver', {'amount': '100'}));
      final none = headline({'budget': null}, from: 'past');
      expect(_note(none), trKey('uiRoutePastPlain'));
    });

    test('藏起金額時，句子裡也沒有數字', () {
      final text = _note(headline({}, hidden: true));
      expect(text, contains(hiddenAmount));
      expect(text, isNot(contains('1,070')));
    });
  });

  test('桌面小工具的摘要和原本一樣', () {
    final data = HomeData.fromJson(demo('home'));
    final dashboard = data.toDashboard();
    expect(dashboard.yearMonth, '2026-12');
    expect(dashboard.net, 33263);
    expect(dashboard.todayExpense, 306);
    expect(
      dashboard.bankBalance + dashboard.stockMarketValue,
      closeTo(data.worth.total, .01),
    );
    expect(dashboard.recent.first.note, '公車');
  });

  group('讀資料', () {
    late FakeHomeServer server;
    final synced = <HomeData>[];

    /// 建一個首頁並等它讀完。
    Future<HomeController> open({String userId = 'demo'}) async {
      final home = HomeController(userId: userId, onCurrentLoaded: synced.add);
      addTearDown(home.dispose);
      await home.start();
      await pumpEventQueue();
      return home;
    }

    setUp(() async {
      synced.clear();
      server = FakeHomeServer()..install();
      await ApiClient.instance.setActiveLedgerId('personal:test');
    });

    test('讀到本月就更新小工具，看過去的月份不會', () async {
      final home = await open();
      expect(home.data!.expense, 35237);
      expect(synced, hasLength(1));
      home.shiftMonth(-1);
      await pumpEventQueue();
      expect(home.data!.month, DateTime(2026, 11));
      expect(home.isCurrent, isFalse);
      expect(synced, hasLength(1));
      expect(home.todoCount, greaterThan(0), reason: '待處理是現在的事');
    });

    test('不能看未來的月份，回到本月後由伺服器決定是哪個月', () async {
      final home = await open();
      home.shiftMonth(1);
      expect(home.isCurrent, isTrue);
      expect(server.to('/api/home'), hasLength(1));
      home.shiftMonth(-1);
      await pumpEventQueue();
      home.shiftMonth(1);
      await pumpEventQueue();
      expect(home.isCurrent, isTrue);
      expect(home.data!.month, DateTime(2026, 12));
      expect(server.to('/api/home').last.url.query, isEmpty);
    });

    test('本月還沒讀到就先看上個月，往後也不會走到未來', () async {
      server.others['/api/home'] = (request) {
        final month = request.url.queryParameters['yearMonth'];
        if (month == null) throw const SocketException('offline');
        return {
          ...demo(month == '2026-12' ? 'home' : 'past'),
          'yearMonth': month,
        };
      };
      final home = await open();
      expect(home.data, isNull);
      LedgerClock.overrideUtcNow = () => DateTime.utc(2026, 12, 24, 4);
      addTearDown(() => LedgerClock.overrideUtcNow = null);
      home.shiftMonth(-1);
      await pumpEventQueue();
      expect(home.month, DateTime(2026, 11));
      server.others.clear();
      home.shiftMonth(1);
      expect(home.isCurrent, isTrue, reason: '本月不用再「回到本月」');
      await pumpEventQueue();
      home.shiftMonth(1);
      expect(home.month, DateTime(2026, 12));
    });

    test('手機的日期比帳本快一個月時，往前一個月就是本月', () async {
      server.others['/api/home'] = (request) =>
          request.url.queryParameters['yearMonth'] == null
          ? throw const SocketException('offline')
          : demo('home');
      LedgerClock.overrideUtcNow = () => DateTime.utc(2027, 1, 1, 12);
      addTearDown(() => LedgerClock.overrideUtcNow = null);
      final home = await open();
      expect(home.month, DateTime(2027));
      home.shiftMonth(-1);
      await pumpEventQueue();
      expect(home.data!.month, DateTime(2026, 12));
      expect(home.isCurrent, isTrue);
    });

    test('更新失敗留著上次的內容，再讀成功就恢復', () async {
      final home = await open();
      final before = home.savedAt;
      server.broken.add('/api/home');
      server.home['expense'] = 1;
      await home.load();
      expect((home.failed, home.data!.expense), (true, 35237));
      expect(home.savedAt, before);
      server.broken.clear();
      await home.load();
      expect((home.failed, home.data!.expense), (false, 1));
    });

    test('已經不能看這本帳時，之前的內容也拿掉', () async {
      final home = await open();
      await HomeCache.write(
        ledgerId: 'personal:test',
        ledger: '',
        savedAt: DateTime(2026, 12, 24),
        body: demo('home'),
      );
      server.rejected['/api/home'] = 403;
      await home.refresh();
      expect(home.failed, isTrue);
      expect((home.data, home.latest, home.todo), (null, null, null));
      expect(home.worth.data, isNull);
      expect(await HomeCache.read('personal:test'), isNull);
      home.shiftMonth(-1);
      expect(home.data, isNull);

      server.rejected.clear();
      home.showMonth(null);
      await pumpEventQueue();
      expect(home.data!.expense, 35237);
      expect(home.worth.data, isNotEmpty);
    });

    test('比較慢的舊月份不會蓋掉後來選的月份', () async {
      final home = await open();
      final slow = Completer<void>();
      ApiClient.testClientFactory = () => MockClient((request) async {
        if (request.url.queryParameters['yearMonth'] == '2026-11') {
          await slow.future;
        }
        return server.handle(request);
      });
      home.shiftMonth(-1);
      home.shiftMonth(1);
      await pumpEventQueue();
      slow.complete();
      await pumpEventQueue();
      expect(home.isCurrent, isTrue);
      expect(home.data!.month, DateTime(2026, 12));
      expect(home.loading, isFalse);
    });

    test('一塊讀不到只影響那一塊', () async {
      server.broken.add('/api/net-worth');
      final home = await open();
      expect(home.failed, isFalse);
      expect((home.worth.failed, home.worth.data), (true, null));
      server.broken.clear();
      home.retry(home.worth);
      await pumpEventQueue();
      expect(home.worth.failed, isFalse);
      expect(home.worth.data, isNotEmpty);
    });

    test('沒打開的模組不去讀', () async {
      await open();
      expect(server.to('/api/net-worth'), hasLength(1));
      expect(server.to('/api/stocks'), isEmpty);
      expect(server.to('/api/goals'), isEmpty);
    });

    group('上次的內容', () {
      Future<void> save(String ledgerId) => HomeCache.write(
        ledgerId: ledgerId,
        ledger: '我們家',
        savedAt: DateTime(2026, 12, 23, 9),
        body: demo('home'),
      );

      test('連不上時先顯示，並記得是什麼時候的', () async {
        await save('personal:test');
        server.down = true;
        final home = await open();
        expect(home.data!.expense, 35237);
        expect(home.savedAt, DateTime(2026, 12, 23, 9));
        expect(home.failed, isTrue);
      });

      test('別本帳本的不會拿來用', () async {
        await save('personal:other');
        server.down = true;
        expect((await open()).data, isNull);
      });

      test('存的內容壞掉就當作沒有', () async {
        HomeCache.overrideBackend!['assetpilot.home-cache.v1'] = '{壞掉';
        expect(await HomeCache.read('personal:test'), isNull);
        await save('personal:test');
        await HomeCache.clear();
        expect(HomeCache.overrideBackend, isEmpty);
      });
    });

    group('版面', () {
      const store = HomePreferenceStore();
      final mine = HomeLayoutPreference(
        order: ['goals', ...homeModuleIds.where((id) => id != 'goals')],
        hidden: const {'recent'},
      );

      test('用伺服器的，並留一份在這台裝置', () async {
        server.home['layout'] = mine.toJson();
        final home = await open();
        expect(home.layout, mine);
        expect(await store.loadHomeLayout(userId: 'demo'), (
          layout: mine,
          pending: false,
        ));
      });

      test('連不上時用這台裝置上次的', () async {
        await store.saveHomeLayout(mine, pending: false, userId: 'demo');
        server.down = true;
        expect((await open()).layout, mine);
      });

      test('儲存會送到伺服器；打開的模組馬上去讀', () async {
        final home = await open();
        expect(await home.saveLayout(mine), isTrue);
        await pumpEventQueue();
        final sent = server.to('/api/user/settings/home', 'PUT').single;
        expect(HomeLayoutPreference.tryParse(jsonDecode(sent.body)), mine);
        expect(home.goals.data, hasLength(2));
      });

      test('送不出去先留著，下次連上再送，不會被伺服器的舊版面蓋掉', () async {
        final first = await open();
        server.broken.add('/api/user/settings/home');
        expect(await first.saveLayout(mine), isFalse);
        expect(first.layout, mine);

        server.broken.clear();
        final second = await open();
        expect(second.layout, mine);
        expect(
          server.to('/api/user/settings/home', 'PUT'),
          hasLength(greaterThan(1)),
        );
        expect((await store.loadHomeLayout(userId: 'demo'))!.pending, isFalse);
      });

      test('存好以前就送出的讀取比較晚回來，不能換回舊的版面', () async {
        final home = await open();
        final slow = Completer<void>();
        ApiClient.testClientFactory = () => MockClient((request) async {
          final reply = await server.handle(request);
          if (request.url.path == '/api/home') await slow.future;
          return reply;
        });
        final reading = home.refresh();
        await pumpEventQueue();
        expect(await home.saveLayout(mine), isTrue);
        slow.complete();
        await reading;
        expect(home.layout, mine);
        expect((await store.loadHomeLayout(userId: 'demo'))!.layout, mine);
      });

      test('連續改兩次，最後送出的是後面那次', () async {
        final home = await open();
        final defaults = HomeLayoutPreference.defaults();
        await Future.wait([home.saveLayout(mine), home.saveLayout(defaults)]);
        final sent = server.to('/api/user/settings/home', 'PUT').last;
        expect(HomeLayoutPreference.tryParse(jsonDecode(sent.body)), defaults);
        expect(home.layout, defaults);
      });
    });

    test('登入後會記住內容，登出就清掉', () async {
      FlutterSecureStorage.setMockInitialValues({
        'authCookie': 'authToken=test-only',
      });
      await ApiClient.instance.init();
      final home = await open();
      final saved = await HomeCache.read('personal:test');
      expect(saved!.body['expense'], home.data!.expense);
      expect(saved.ledger, trKey('ledgerPersonal'));

      server.others['/api/auth/logout'] = (_) => {'ok': true};
      await ApiClient.instance.logout();
      expect(HomeCache.overrideBackend, isEmpty);
      await home.load();
      await pumpEventQueue();
      expect(HomeCache.overrideBackend, isEmpty, reason: '登出後不能再寫回去');
    });
  });
}
