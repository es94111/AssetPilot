// 首頁的各種情況。平常只檢查不溢出、不出錯；要存成圖：
//   AP_SHOTS=/tmp/shots flutter test test/home/home_gallery_test.dart
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/offline/home_cache.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/home/home_controller.dart';
import 'package:assetpilot/ui/shell.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart';
import 'fixture.dart';

const _light = Brightness.light, _dark = Brightness.dark;
late FakeHomeServer _server;

/// 一張看完整頁。
const _longIos = Device(
  'ios-full',
  TargetPlatform.iOS,
  Size(393, 2450),
  59,
  34,
);
const _allIos = Device('ios-all', TargetPlatform.iOS, Size(393, 3300), 59, 34);
const _longPad = Device(
  'pad-full',
  TargetPlatform.iOS,
  Size(834, 1700),
  24,
  20,
);
const _longNarrow = Device(
  'w360-full',
  TargetPlatform.android,
  Size(360, 4600),
  32,
  24,
);

class _Shell extends StatefulWidget {
  const _Shell();

  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  final _navigators = {
    for (final id in apSectionIds) id: GlobalKey<NavigatorState>(),
  };

  @override
  Widget build(BuildContext context) => ApShell(
    selected: 'home',
    pinned: const ['transactions', 'stocks'],
    navigators: _navigators,
    pageBuilder: (id) => id == 'home'
        ? DashboardScreen(preferenceUserId: 'demo', onLedgerChanged: () {})
        : const SizedBox(),
    onSelected: (_) {},
    onAdd: (_) {},
  );
}

void main() {
  void shot(
    String name,
    Device device, {
    Brightness brightness = _light,
    double scale = 1,
    void Function(FakeHomeServer server)? setUp,
    Future<void> Function(WidgetTester tester)? before,
    Future<void> Function(WidgetTester tester)? act,
  }) => testWidgets('$name ${device.name} ${brightness.name} $scale', (
    tester,
  ) async {
    final server = _server = FakeHomeServer()..install();
    setUp?.call(server);
    await before?.call(tester);
    await shoot(
      tester,
      name,
      device,
      const _Shell(),
      brightness: brightness,
      textScale: scale,
      act: () async {
        await tester.pump(const Duration(seconds: 3)); // 失敗時會重試一次
        await tester.pump(const Duration(milliseconds: 400));
        await act?.call(tester);
      },
    );
  });

  // 一般的一天
  for (final (device, brightness, scale) in [
    (Device.iphone, _light, 1.0),
    (Device.iphone, _dark, 1.0),
    (Device.iphone, _light, 2.0),
    (Device.android, _light, 1.0),
    (Device.android, _dark, 1.0),
    (Device.narrow, _light, 1.0),
    (Device.narrow, _light, 2.0),
    (Device.tablet, _light, 1.0),
    (Device.tablet, _dark, 1.0),
    (Device.se, _light, 1.0),
    (_longIos, _light, 1.0),
    (_longIos, _dark, 1.0),
    (_longPad, _light, 1.0),
    (_longNarrow, _light, 2.0),
  ]) {
    shot('home', device, brightness: brightness, scale: scale);
  }

  final cases = <String, void Function(FakeHomeServer s)>{
    'dawn': (s) => s.home['hour'] = 6.2,
    'dusk': (s) => s.home['hour'] = 17.5,
    'night': (s) => s.home['hour'] = 21.0,
    'no-budget': (s) => s.home['budget'] = null,
    'over': (s) => s.home
      ..['expense'] = 48737
      ..['net'] = 19763
      ..['daily'][20] = 13986
      ..['budget'] = {
        'total': 45000,
        'fixedLeft': 1200,
        'left': -4937,
        'perDay': null,
      },
    'tight': (s) => s.home['budget'] = {
      'total': 36000,
      'fixedLeft': 1200,
      'left': -437,
      'perDay': null,
    },
    'empty': (s) {
      for (final point in s.netWorth['points'] as List) {
        (point as Map)['total'] = 0;
      }
      s.home
        ..['income'] = 0
        ..['expense'] = 0
        ..['net'] = 0
        ..['budget'] = null
        ..['previous'] = null
        ..['daily'] = List.filled(24, 0)
        ..['previousDaily'] = <num>[]
        ..['categories'] = <Object>[]
        ..['incomeCategories'] = <Object>[]
        ..['recent'] = <Object>[]
        ..['upcoming'] = {
          'days': 7,
          'expense': 0,
          'income': 0,
          'items': <Object>[],
        }
        ..['netWorth'] = {'total': 0, 'cash': 0, 'stocks': 0, 'debt': 0}
        ..['todo'] = <String, Object?>{};
    },
    'big': (s) => s.home
      ..['income'] = 987654321
      ..['net'] = 864197532
      ..['expense'] = 123456789
      ..['daily'][5] = 123421552
      ..['categories'][0]['amount'] = 123421552
      ..['recent'][0]['amount'] = 123456789
      ..['recent'][0]['note'] = '一間名字真的很長很長的進口家具行敦化南路旗艦店'
      ..['budget'] = {
        'total': 987654321,
        'fixedLeft': 1200,
        'left': 864196332,
        'perDay': 108024541,
      }
      ..['netWorth'] = {
        'total': 1987654321,
        'cash': 999999999,
        'stocks': 987654322,
        'debt': 0,
      },
    'foreign': (s) => s.home
      ..['recent'][0]['currency'] = 'USD'
      ..['recent'][0]['originalAmount'] = 12.5
      ..['recent'][0]['original_amount'] = 12.5
      ..['recent'][0]['amount'] = 398
      ..['recent'][0]['note'] = 'Cloud storage'
      ..['netWorth']['missingRates'] = ['ISK', 'THB']
      ..['netWorth']['unpricedStocks'] = 2,
    'todo': (s) => s.home['todo'] = {
      'invoices': 6,
      'uncategorized': 3,
      'recurring': 1,
      'shortfall': {'date': '2027-01-05', 'balance': -3200},
    },
    'all': (s) => s.home
      ..['layout']['hidden'] = <String>[]
      ..['netWorth']['debt'] = -12222
      ..['upcoming'] = {
        'days': 7,
        'expense': 9699,
        'income': 68500,
        'items': [
          for (final (away, title, type, amount) in [
            (0, '電信費', 'expense', 699),
            (1, '薪水', 'income', 68500),
            (4, '健身房', 'expense', 1200),
            (5, '保險', 'expense', 3800),
            (7, '孝親費', 'expense', 4000),
          ])
            {
              'id': title,
              'kind': 'recurring',
              'date': '2026-12-${24 + away}',
              'daysAway': away,
              'title': title,
              'type': type,
              'amount': amount,
              'accountName': '薪轉戶',
            },
        ],
      },
    'all-hidden': (s) =>
        s.home['layout']['hidden'] = [...s.home['layout']['order'] as List],
    'broken': (s) {
      s.home['layout']['hidden'] = <String>[];
      s.broken.addAll(['/api/net-worth', '/api/stocks', '/api/goals']);
    },
  };
  for (final MapEntry(key: name, value: change) in cases.entries) {
    final long = const {'all', 'broken', 'big', 'foreign', 'empty'};
    shot(name, long.contains(name) ? _longIos : Device.iphone, setUp: change);
    shot(name, _longNarrow, scale: 2, setUp: change);
  }
  shot('empty', _longPad, setUp: cases['empty']);
  shot('all', _allIos, setUp: cases['all']);
  shot('all', _longPad, setUp: cases['all']);

  Future<void> previous(WidgetTester tester) async {
    await tester.tap(find.byIcon(ApIcons.chevronLeft));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
  }

  // 今天是 2026/12/24，按 21 次就是 2025 年 3 月。
  Future<void> lastYear(WidgetTester tester) async {
    for (var i = 0; i < 21; i++) {
      await tester.tap(find.byIcon(ApIcons.chevronLeft));
    }
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
  }

  void inMarch(FakeHomeServer s) => s.past['yearMonth'] = '2025-03';

  shot('last-year', _longIos, setUp: inMarch, act: lastYear);
  shot('last-year', Device.narrow, scale: 2, setUp: inMarch, act: lastYear);
  shot('last-year', Device.tablet, setUp: inMarch, act: lastYear);
  shot('past', _longIos, act: previous);
  shot('past', _longIos, brightness: _dark, act: previous);
  shot('past', _longPad, act: previous);
  shot(
    'past-failed',
    Device.iphone,
    act: (tester) async {
      // 這個月沒有看過，又連不上：說明原因，和月份無關的留著。
      _server.down = true;
      ConnectivityService.instance.isOnline.value = false;
      await previous(tester);
      await tester.pump(const Duration(seconds: 3));
    },
  );
  shot('past', Device.iphone, act: previous);
  shot('past', Device.tablet, act: previous);
  shot('past', _longNarrow, scale: 2, act: previous);
  shot('hidden', _longIos, before: (_) => setAmountsHidden(true));

  for (final device in [Device.iphone, Device.narrow]) {
    shot(
      'read-only',
      device,
      setUp: (s) => s.others['/api/ledgers'] = (_) => [
        {
          'id': 'family',
          'name': '我們家的共同生活帳本',
          'isShared': true,
          'role': 'viewer',
          'memberCount': 3,
        },
      ],
      before: (_) =>
          ApiClient.instance.setActiveLedgerId('family', readOnly: true),
    );
  }

  Future<void> remembered(WidgetTester tester) async {
    await HomeCache.write(
      ledgerId: '',
      ledger: '個人帳本',
      savedAt: DateTime(2026, 12, 24, 9, 12),
      body: demo('home'),
    );
    ConnectivityService.instance.isOnline.value = false;
  }

  for (final (device, scale) in [(Device.iphone, 1.0), (_longNarrow, 2.0)]) {
    shot(
      'offline',
      device,
      scale: scale,
      setUp: (s) => s.down = true,
      before: remembered,
    );
    shot(
      'offline-first',
      device,
      scale: scale,
      setUp: (s) => s.down = true,
      before: (_) async => ConnectivityService.instance.isOnline.value = false,
    );
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final target = find.text(text);
    for (var i = 0; i < 20 && target.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
      await tester.pump();
    }
    // 放在畫面中間，才不會躲在頂欄或導覽後面。
    await Scrollable.ensureVisible(tester.element(target), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  for (final (device, brightness, scale) in [
    (Device.iphone, _light, 1.0),
    (Device.iphone, _dark, 1.0),
    (Device.android, _light, 1.0),
    (Device.narrow, _light, 2.0),
    (Device.tablet, _light, 1.0),
  ]) {
    shot(
      'editor',
      device,
      brightness: brightness,
      scale: scale,
      act: (tester) => tapText(tester, '編輯首頁'),
    );
    shot(
      'calc',
      device,
      brightness: brightness,
      scale: scale,
      act: (tester) => tapText(tester, '12 月還能花'),
    );
  }
  shot(
    'todos',
    Device.iphone,
    setUp: cases['todo'],
    act: (tester) => tapText(tester, '還有 3 件'),
  );
  shot(
    'ledgers',
    Device.iphone,
    setUp: (s) => s.others['/api/ledgers'] = (_) => [
      {'id': 'personal:demo', 'name': '', 'isPersonal': true, 'role': 'owner'},
      {
        'id': 'family',
        'name': '我們家',
        'isShared': true,
        'role': 'viewer',
        'memberCount': 3,
      },
    ],
    // 主畫面會先讀好帳本清單，知道有第二本才寫名稱。
    before: (_) => ApiClient.instance.ledgers(),
    act: (tester) => tapText(tester, '個人帳本'),
  );
  shot(
    'scrolled',
    Device.iphone,
    act: (tester) async {
      await tester.drag(find.text('最近交易'), const Offset(0, -500));
      await tester.pumpAndSettle();
    },
  );

  test('月份的寫法', () {
    expect(HomeController.keyOf(DateTime(2026, 3)), '2026-03');
  });
}
