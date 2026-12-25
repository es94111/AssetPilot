// 帳戶頁的各種畫面。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/accounts/account_form.dart';
import 'package:assetpilot/screens/accounts/accounts_store.dart';
import 'package:assetpilot/screens/accounts/rates_screen.dart';
import 'package:assetpilot/screens/accounts/repay_screen.dart';
import 'package:assetpilot/screens/accounts_screen.dart';
import 'package:assetpilot/ui/shell.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart';
import 'fixture.dart';

const _light = Brightness.light;
const _dark = Brightness.dark;
const _wide = Device('padl', TargetPlatform.iOS, Size(1112, 834), 24, 20);
const _lying = Device('land', TargetPlatform.iOS, Size(852, 393), 0, 21);

const _every = [
  (Device.iphone, _light, 1.0),
  (Device.iphone, _dark, 1.0),
  (Device.android, _light, 1.0),
  (Device.narrow, _light, 1.0),
  (Device.narrow, _light, 2.0),
  (Device.tablet, _light, 1.0),
  (_wide, _dark, 1.0),
];

const _phones = [
  (Device.iphone, _light, 1.0),
  (Device.android, _dark, 1.0),
  (Device.narrow, _light, 2.0),
];

const _one = [(Device.iphone, _light, 1.0)];

class _App extends StatelessWidget {
  _App();

  final _navigators = {
    for (final id in apSectionIds) id: GlobalKey<NavigatorState>(),
  };

  @override
  Widget build(BuildContext context) => ApShell(
    selected: 'accounts',
    pinned: const ['transactions', 'accounts'],
    navigators: _navigators,
    pageBuilder: (id) =>
        id == 'accounts' ? const AccountsScreen() : const SizedBox(),
    onSelected: (_) {},
    onAdd: (_) {},
  );
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> _shots(
  WidgetTester tester,
  String name,
  List<(Device, Brightness, double)> looks, {
  Widget Function()? page,
  Future<void> Function()? act,
}) async {
  for (final (device, brightness, scale) in looks) {
    await shoot(
      tester,
      name,
      device,
      page?.call() ?? _App(),
      brightness: brightness,
      textScale: scale,
      act: () async {
        await _settle(tester);
        await act?.call();
        await _settle(tester);
      },
    );
  }
}

/// iPhone 的確認視窗用系統字型，測試環境沒有，改用內建字型才看得到字。
Future<void> _loadSystemFont() async {
  for (final family in ['CupertinoSystemText', 'CupertinoSystemDisplay']) {
    final loader = FontLoader(family)
      ..addFont(rootBundle.load('assets/fonts/NotoSansTC.ttf'));
    await loader.load();
  }
}

void main() {
  setUpAll(_loadSystemFont);

  List<Account> parsed(AccountServer server) => [
    for (final row in server.accounts) Account.fromJson(row),
  ];

  /// 清單的內容或右邊明細，挑可以上下捲的那一個。
  Future<void> scroll(WidgetTester tester, double by) async {
    await tester.drag(find.byType(ListView).last, Offset(0, -by));
    await _settle(tester);
  }

  Future<void> open(WidgetTester tester, String id) async {
    final row = find.byKey(ValueKey('account-$id'), skipOffstage: false);
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(row);
    await tester.pump();
    await tester.tap(row);
    await _settle(tester);
  }

  testWidgets('清單', (tester) async {
    await AccountServer().install();
    await _shots(tester, 'list', _every);
    await _shots(tester, 'list-end', _phones, act: () => scroll(tester, 2000));
  });

  testWidgets('信用卡明細', (tester) async {
    await AccountServer().install();
    await _shots(tester, 'card', _every, act: () => open(tester, 'card'));
    await _shots(
      tester,
      'card-end',
      _phones,
      act: () async {
        await open(tester, 'card');
        await scroll(tester, 2000);
      },
    );
  });

  testWidgets('銀行與外幣明細', (tester) async {
    await AccountServer().install();
    await _shots(tester, 'bank', _phones, act: () => open(tester, 'bank'));
    await _shots(tester, 'yen', _one, act: () => open(tester, 'yen'));
    await _shots(tester, 'trip', _one, act: () => open(tester, 'trip'));
  });

  testWidgets('還款', (tester) async {
    final server = AccountServer();
    await server.install();
    Widget page() => RepayScreen(accounts: parsed(server));
    Future<void> fill() async {
      for (final key in ['5', '00', '0']) {
        await tester.tap(find.text(key).last);
        await tester.pump();
      }
    }

    await _shots(tester, 'repay-empty', _one, page: page);
    await _shots(
      tester,
      'repay',
      [..._every, (Device.se, _light, 1.0), (_lying, _light, 1.0)],
      page: page,
      act: fill,
    );
    await _shots(
      tester,
      'repay-all',
      _one,
      page: page,
      act: () => tester.tap(find.byType(ApChip).first),
    );
    // 只還一張，上一期帳單還差一些。
    server.byId('card')['lastCyclePayment'] = 5030;
    Widget one() => RepayScreen(
      accounts: parsed(server),
      start: parsed(server).firstWhere((a) => a.id == 'card'),
    );
    await _shots(
      tester,
      'repay-one',
      [..._every, (Device.se, _light, 1.0)],
      page: one,
      act: () => tester.tap(find.textContaining('上一期還差')),
    );
    await _shots(
      tester,
      'repay-which',
      _phones,
      page: one,
      act: () => tester.tap(find.text('2 張一起還')),
    );
    await _shots(
      tester,
      'repay-extra',
      _phones,
      page: page,
      act: () async {
        await fill();
        await fill();
        await tester.tap(find.byKey(const ValueKey('add-save')));
      },
    );
    for (final (name, look) in [('repay-done', _phones)]) {
      for (final each in look) {
        server.accounts = sampleAccounts();
        await _shots(
          tester,
          name,
          [each],
          page: page,
          act: () async {
            await fill();
            await tester.tap(find.byKey(const ValueKey('add-save')));
          },
        );
      }
    }
    server.accounts = [
      for (final row in sampleAccounts())
        if (row['id'] != 'card') {...row, 'linkedBankId': null},
    ];
    await _shots(tester, 'repay-link', _phones, page: page);
  });

  testWidgets('不確定有沒有記到', (tester) async {
    final server = AccountServer();
    await server.install();
    var sent = false;
    server.override = (request) {
      if (request.method == 'POST') sent = true;
      return sent ? reply({'error': 'timeout'}, 504) : null;
    };
    await _shots(
      tester,
      'repay-unsure',
      _phones,
      page: () => RepayScreen(accounts: parsed(server)),
      act: () async {
        await tester.tap(find.byType(ApChip).first);
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('add-save')));
        await tester.pump(const Duration(seconds: 3));
        sent = false;
      },
    );
  });

  testWidgets('新增與編輯', (tester) async {
    final server = AccountServer();
    await server.install();
    await _shots(
      tester,
      'form-new',
      _phones,
      page: () => AccountFormScreen(accounts: parsed(server)),
    );
    await _shots(
      tester,
      'form-errors',
      _one,
      page: () => AccountFormScreen(accounts: parsed(server)),
      act: () => tester.tap(find.byKey(const ValueKey('account-save'))),
    );
    await _shots(
      tester,
      'form-card',
      [..._phones, (Device.tablet, _light, 1.0)],
      page: () => AccountFormScreen(
        existing: parsed(server).firstWhere((a) => a.id == 'card'),
        accounts: parsed(server),
      ),
    );
  });

  testWidgets('別的裝置剛改過', (tester) async {
    final server = AccountServer();
    await server.install();
    await _shots(
      tester,
      'conflict',
      _phones,
      page: () => AccountFormScreen(
        existing: Account.fromJson(sampleAccounts().first),
        accounts: parsed(server),
      ),
      act: () async {
        server.accounts = [
          for (final row in sampleAccounts())
            row['id'] == 'bank'
                ? {...row, 'name': '薪水戶頭', 'updatedAt': 2000}
                : row,
        ];
        await tester.enterText(find.byType(TextField).first, '薪轉戶（主要）');
        await tester.tap(find.byKey(const ValueKey('account-save')));
      },
    );
  });

  testWidgets('匯率', (tester) async {
    final server = AccountServer();
    await server.install();
    server
      ..accounts = [
        ...sampleAccounts(),
        for (final code in ['GBP', 'HKD'])
          account(code, code, 'cash', 100, {'currency': code}),
      ]
      ..missingRates = const ['GBP'];
    final store = AccountsStore();
    addTearDown(store.dispose);
    await store.load();
    Widget page() => RatesScreen(store: store);
    await _shots(tester, 'rates', _every, page: page);
    await _shots(
      tester,
      'rates-edit',
      _phones,
      page: page,
      act: () => tester.tap(find.text('美元 USD')),
    );
  });

  testWidgets('刪除與停用的確認', (tester) async {
    await AccountServer().install();
    await _shots(
      tester,
      'in-use',
      [_phones[0], _phones[1]],
      act: () async {
        await open(tester, 'bank');
        await tester.tap(find.byTooltip('刪除帳戶'));
      },
    );
    await _shots(
      tester,
      'delete',
      [_phones[0], _phones[1]],
      act: () async {
        await open(tester, 'yen');
        await tester.tap(find.byTooltip('刪除帳戶'));
      },
    );
  });

  testWidgets('沒有帳戶、二十個、名稱很長、九位數', (tester) async {
    final server = AccountServer(accounts: [])..stocks = 0;
    await server.install();
    await _shots(tester, 'empty', _phones);
    server
      ..stocks = 987654321
      ..accounts = [
        for (var i = 0; i < 20; i++)
          account(
            'a$i',
            '帳戶 ${i + 1}',
            ['bank', 'credit_card', 'cash', 'virtual_wallet'][i % 4],
            i % 4 == 1 ? -1200 * i : 3500 * i,
            i % 4 == 1 ? closing5 : const {},
          ),
      ];
    await _shots(tester, 'twenty', _phones);
    const long = '名稱非常非常長的共同生活費與房貸扣款專用帳戶（請勿動用）';
    server.accounts = [
      account('bank', long, 'bank', 123456789, {'excludeFromTotal': true}),
      account('usd', '海外投資帳戶', 'bank', 9876543.21, {'currency': 'USD'}),
      account('card', '$long卡', 'credit_card', -987654321, {
        ...closing5,
        'cycleSpending': 123456789,
        'linkedBankId': 'bank',
      }),
      account('fx', '歐洲旅行卡', 'credit_card', -1234567.89, {
        ...closing5,
        'currency': 'USD',
        'cycleSpending': 1234567.89,
        'linkedBankId': 'bank',
      }),
    ];
    await _shots(tester, 'extreme', [
      ..._phones,
      (Device.narrow, _light, 1.0),
      (Device.tablet, _light, 1.0),
    ]);
    await _shots(
      tester,
      'extreme-card',
      _phones,
      act: () => open(tester, 'card'),
    );
    await _shots(
      tester,
      'extreme-repay',
      _phones,
      page: () => RepayScreen(accounts: parsed(server)),
      act: () => tester.tap(find.byType(ApChip).first),
    );
  });

  testWidgets('缺匯率、停用、多繳、沒有結帳日', (tester) async {
    final server = AccountServer(
      accounts: [
        account('bank', '薪轉戶', 'bank', 186400),
        account('eur', '歐元存款', 'bank', 800, {'currency': 'EUR'}),
        account('card', '現金回饋卡', 'credit_card', 520, closing5),
        account('none', '新辦的卡', 'credit_card', 0),
        account('odd', '儲值卡', 'other', 300),
        account('old', '舊卡', 'credit_card', -2300, {'isActive': false}),
        account('older', '更舊的卡', 'credit_card', 0, {'isActive': false}),
      ],
    )..missingRates = ['EUR'];
    await server.install();
    await _shots(tester, 'odd', _phones);
    await _shots(tester, 'odd-end', _one, act: () => scroll(tester, 2000));
    await _shots(tester, 'odd-eur', _one, act: () => open(tester, 'eur'));
    await _shots(tester, 'odd-none', _one, act: () => open(tester, 'none'));
    await _shots(
      tester,
      'odd-old',
      _one,
      act: () async {
        // 停用的帳戶收在最後，先展開才看得到。
        await scroll(tester, 2000);
        await tester.tap(find.byKey(const ValueKey('accounts-disabled')));
        await _settle(tester);
        await open(tester, 'old');
      },
    );
  });

  testWidgets('唯讀、隱藏金額', (tester) async {
    final server = AccountServer();
    await server.install(readOnly: true);
    await _shots(tester, 'viewer', _one);
    await _shots(tester, 'viewer-card', _one, act: () => open(tester, 'card'));
    await setAmountsHidden(true);
    await _shots(tester, 'hidden', _one);
    await _shots(tester, 'hidden-card', _one, act: () => open(tester, 'card'));
  });

  testWidgets('離線、讀取失敗、舊的伺服器', (tester) async {
    final server = AccountServer();
    await server.install();
    server.hasHistory = false;
    await _shots(tester, 'old-server', _one, act: () => open(tester, 'bank'));
    server.hasHistory = true;
    for (final look in _phones) {
      server.down = false;
      await _shots(
        tester,
        'stale',
        [look],
        act: () async {
          server.down = true;
          ConnectivityService.instance.isOnline.value = false;
          await tester.drag(find.byType(ListView).first, const Offset(0, 300));
          for (var i = 0; i < 20; i++) {
            await tester.pump(const Duration(seconds: 2));
          }
        },
      );
      ConnectivityService.instance.isOnline.value = true;
    }
    server.down = true;
    Future<void> wait() => tester.pump(const Duration(seconds: 5));
    await _shots(tester, 'offline', _phones, act: wait);
    server
      ..down = false
      ..override = (request) => request.url.path == '/api/home'
          ? null
          : reply({'error': 'boom'}, 500);
    await _shots(tester, 'broken', _one, act: wait);
    server.override = (request) =>
        request.url.path == '/api/home' ? reply({'error': 'boom'}, 500) : null;
    await _shots(tester, 'no-worth', _one, act: wait);
    server.override = (request) =>
        request.url.path == '/api/transactions' ||
            request.url.path.endsWith('/cycles')
        ? reply({'error': 'boom'}, 500)
        : null;
    await _shots(tester, 'card-broken', _one, act: () => open(tester, 'card'));
  });
}
