// 首頁的引導卡：記第一筆、起步清單、好久不見。要放哪一張的規則在 server/internal/dashboard/start_test.go，
// 換算和動畫的規則和網頁的 tests/lib/startCard.test.ts 相同。
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/ledger_changes.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/entry/guide_center.dart';
import 'package:assetpilot/screens/entry/guide_player.dart';
import 'package:assetpilot/screens/home/home_start.dart';
import 'package:assetpilot/screens/home/home_start_card.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart';
import 'fixture.dart';
import 'start_answers.dart';

HomeStart _list([Set<StartStep> done = const {}]) => HomeStart(
  done.length == 3 ? StartKind.done : StartKind.list,
  name: 'list',
  done: done,
);
const _first = HomeStart(StartKind.start);
const _budget = StartStep.budget,
    _balance = StartStep.balance,
    _recurring = StartStep.recurring;

Account _account(Json more) => Account.fromJson({
  'id': 'x',
  'name': '帳戶',
  'category': 'bank',
  'currency': 'TWD',
  'balance': 0,
  'initialBalance': 0,
  'isActive': true,
  ...more,
});

void main() {
  group('規則', () {
    test('看不懂的卡片當成沒有', () {
      expect(HomeStart.tryParse(null), isNull);
      expect(HomeStart.tryParse({'card': 'later'}), isNull);
      expect(HomeStart.tryParse({'card': 'back', 'name': 'x'}), isNull);
      final list = HomeStart.tryParse({
        'card': 'list',
        'name': 'list',
        'steps': {'budget': true, 'balance': false, 'new': true},
      })!;
      expect(list.done, {_budget});
      expect(list.count, 2);
    });

    test('只有剛做完的那一件會演', () {
      expect(justDone(_first, _list()), 'recorded');
      expect(justDone(_list(), _list({_budget})), 'budget');
      expect(
        justDone(_list({_budget}), _list({_budget, _recurring})),
        'recurring',
      );
      expect(justDone(_list(), _list({_budget, _balance})), 'balance');
      expect(
        justDone(
          _list({_budget, _balance}),
          _list({_budget, _balance, _recurring}),
        ),
        'recurring',
      );
      expect(justDone(null, _list({_budget})), isNull);
      expect(justDone(_list({_budget}), _list({_budget})), isNull);
      expect(justDone(_list({_budget}), _list()), isNull);
      expect(justDone(_first, _list(StartStep.values.toSet())), isNull);
      expect(justDone(_first, const HomeStart(StartKind.back)), isNull);
    });

    test('每一種進度都有排好的小圖', () {
      final sets = [
        for (var bits = 0; bits < 8; bits++)
          {
            for (final s in StartStep.values)
              if (bits >> s.index & 1 == 1) s,
          },
      ];
      for (final start in [
        _first,
        const HomeStart(StartKind.back),
        ...sets.map(_list),
      ]) {
        final films = {
          restingFilm(start),
          if (start.kind == StartKind.list) ...start.done.map((s) => s.name),
        };
        for (final film in films) {
          final file = 'assets/guide/${filmAsset(film, start)}.json';
          expect(File(file).existsSync(), isTrue, reason: file);
        }
      }
    });

    test('月底剩五天以內，預算連下個月一起設', () {
      expect(budgetMonths(DateTime(2026, 12), 6), [DateTime(2026, 12)]);
      expect(budgetMonths(DateTime(2026, 12), 5), [
        DateTime(2026, 12),
        DateTime(2027),
      ]);
    });

    test('現在有多少錢：填在台幣的現金，記過的收支要扣回去', () {
      final bank = _account({'id': 'bank'});
      final cash = _account({'id': 'cash', 'category': 'cash'});
      expect(pocketOf([bank, cash])?.id, 'cash');
      expect(
        pocketOf([
          _account({'category': 'credit_card'}),
          bank,
        ])?.id,
        'bank',
      );
      for (final other in [
        {'category': 'credit_card'},
        {'category': 'securities'},
        {'category': 'cash', 'currency': 'USD'},
        {'category': 'cash', 'isActive': false},
      ]) {
        expect(pocketOf([_account(other)]), isNull);
      }
      expect(openingBalance(_account({'balance': -120}), 5000), 5120);
      expect(
        openingBalance(_account({'balance': 880, 'initialBalance': 1000}), 880),
        1000,
      );
    });
  });

  late FakeStartServer server;

  setUp(() async {
    server = FakeStartServer(home: emptyHome())..install();
    await ApiClient.instance.setActiveLedgerId('personal:test');
  });

  /// 動畫的檔案要真的去讀，測試的時間才會停下來等。
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pumpAndSettle();
    }
  }

  Future<void> open(
    WidgetTester tester, [
    Size size = const Size(393, 852),
  ]) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(const DashboardScreen(preferenceUserId: 'demo')),
    );
    await settle(tester);
  }

  final card = find.byType(HomeStartCard);
  Finder words(String key, [Map<String, Object>? values]) =>
      find.descendant(of: card, matching: find.text(trKey(key, values ?? {})));
  Future<void> tap(WidgetTester tester, Finder target) async {
    // 放在中間，才不會捲到頂欄下面。
    await Scrollable.ensureVisible(tester.element(target), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await settle(tester);
  }

  /// 用畫面上的數字鍵盤輸入。
  Future<void> type(WidgetTester tester, String digits) async {
    for (final digit in digits.split('')) {
      await tester.tap(find.widgetWithText(InkWell, digit).last);
      await tester.pump();
    }
  }

  GuideCardArt art(WidgetTester tester) =>
      tester.widget(find.byType(GuideCardArt));
  const start = '/api/user/settings/start';

  testWidgets('新帳號：小手機不用捲動就按得到記第一筆，取消了還在', (tester) async {
    await open(tester, const Size(375, 667));
    final add = words('uiHomeWelcomeAdd');
    // iPhone SE 的底部導覽大約 64 高。
    expect(tester.getRect(add).bottom, lessThan(667 - 64 - 12));
    await tester.tap(add);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TransactionFormScreen), findsOneWidget);
    await tester.tap(find.byTooltip(trKey('commonClose')));
    await settle(tester);
    expect(add, findsOneWidget);
    await tap(tester, words('uiGuideTitle'));
    expect(find.byType(GuideCenter), findsOneWidget);
  });

  testWidgets('記好第一筆換成清單，填兩個數字，設好固定收支，最後按知道了', (tester) async {
    await open(tester);
    expect(words('uiHomeWelcomeTitle'), findsOneWidget);
    server.home = startedHome();
    ledgerChanges.value++;
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    // 演的是自己剛記的那一筆。
    expect(art(tester).still, isFalse);
    expect(art(tester).values, {'name': '排骨便當', 'amount': '−120'});
    expect(words('uiStartWhy'), findsOneWidget);

    await tap(tester, words('uiAppStartFill'));
    await type(tester, '20000');
    await tester.tap(find.text(trKey('uiPlanSave')));
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(server.budgets, {'2026-12': 20000});
    expect(art(tester).values, {'was': '−120', 'now': '19,880'});
    expect(
      words('uiStartBudgetDone', {'month': 12, 'amount': '19,880'}),
      findsOneWidget,
    );
    expect(words('uiStartLeft', {'count': 2}), findsOneWidget);

    // 讀完到送出之間又記了 200 元：重算以後再存，總資產才會剛好是填的數字。
    server.race = true;
    expect(words('uiStartBalanceHint'), findsOneWidget, reason: '下一件自己打開');
    await tap(tester, words('uiAppStartFill'));
    await type(tester, '5000');
    await tester.tap(find.text(trKey('uiPlanSave')));
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(server.cash['initialBalance'], 5320);
    expect(art(tester).values, {'was': '−120', 'now': '5,000'});

    server.home = startedHome(StartStep.values.toSet());
    ledgerChanges.value++;
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(words('uiStartAllDone'), findsOneWidget);
    await tap(tester, words('uiStartOk'));
    expect(card, findsNothing);
    expect(server.to(start, 'PUT').single.body, contains('"putAway":true'));
    expect(find.text(trKey('uiStartHidden')), findsNothing);
  });

  testWidgets('月底才設的預算，下個月也要有；別的裝置設好的月份不蓋掉', (tester) async {
    server
      ..home = (startedHome()..addAll({'today': '2026-12-30', 'daysLeft': 2}))
      ..budgets['2027-01'] = 9000;
    await open(tester);
    expect(words('uiStartBudgetBoth'), findsOneWidget);
    await tap(tester, words('uiAppStartFill'));
    await type(tester, '20000');
    await tester.tap(find.text(trKey('uiPlanSave')));
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(server.budgets, {'2026-12': 20000, '2027-01': 9000});
  });

  testWidgets('沒存好時留在面板上說明，數字還在', (tester) async {
    server.home = startedHome();
    await open(tester);
    await tap(tester, words('uiAppStartFill'));
    await type(tester, '20000');
    server.broken.add('/api/budgets');
    await tester.tap(find.text(trKey('uiPlanSave')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('20,000'), findsOneWidget);
    expect(find.text(trKey('uiAddServerBusy')), findsOneWidget);
    server.broken.clear();
    await tester.tap(find.text(trKey('uiPlanSave')));
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(server.budgets, {'2026-12': 20000});
  });

  testWidgets('先收起來，按復原會回來；存不進去就放回來並說明', (tester) async {
    server.home = startedHome();
    await open(tester);
    server.putAway = 503;
    await tap(tester, words('uiStartHide'));
    expect(find.text(trKey('uiStartNotKept')), findsOneWidget);
    expect(card, findsOneWidget);
    server.putAway = 200;
    await tap(tester, words('uiStartHide'));
    expect(card, findsNothing);
    await tester.tap(find.text(trKey('uiAppUndo')));
    await settle(tester);
    expect(card, findsOneWidget);
    expect(server.to(start, 'PUT').last.body, contains('"putAway":false'));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('很久沒記帳：說上次記到哪一天，可以去看那個月，看過去的月份時不放', (tester) async {
    server
      ..home = backHome()
      ..past = (demo('past')..['yearMonth'] = '2026-08');
    await open(tester);
    const day = '8 月 20 日';
    expect(words('uiStartBack', {'date': day}), findsOneWidget);
    expect(art(tester).values, {'then': day});
    // 不當成新手，數字和模組都在。
    expect(find.text(trKey('uiAppHomeRecent')), findsOneWidget);
    await tap(tester, words('uiStartLast'));
    expect(
      server.to('/api/home').last.url.queryParameters['yearMonth'],
      '2026-08',
    );
    expect(card, findsNothing);
  });

  testWidgets('別的頁面蓋住時不演，回來才演', (tester) async {
    server.home = startedHome();
    await open(tester);
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    navigator.push(ApPageRoute<void>(builder: (_) => const Scaffold()));
    await settle(tester);
    server.home = startedHome({_recurring});
    ledgerChanges.value++;
    await tester.pump(const Duration(seconds: 6));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump(const Duration(seconds: 6));
    navigator.pop();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isTrue);
    await settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('舊的伺服器和共用帳本沒有引導卡，仍然看得到怎麼開始', (tester) async {
    server.home.remove('start');
    await open(tester);
    expect(card, findsNothing);
    expect(find.text(trKey('uiHomeWelcomeTitle')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await ApiClient.instance.setActiveLedgerId('L');
    await open(tester);
    expect(find.text(trKey('uiHomeWelcomeShared')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    server.books = [
      {'id': 'L', 'name': '我們家', 'role': 'viewer', 'isPersonal': false},
    ];
    await ApiClient.instance.setActiveLedgerId('L', readOnly: true);
    await open(tester);
    expect(find.text(trKey('uiHomeWelcomeViewer')), findsOneWidget);
    expect(find.text(trKey('mobileLegacyAddTransaction')), findsNothing);
  });

  testWidgets('各種尺寸、深色與兩倍字級都不溢出', (tester) async {
    for (final (device, look, scale) in [
      (Device.iphone, Brightness.light, 1.0),
      (Device.android, Brightness.dark, 1.0),
      (Device.se, Brightness.light, 1.0),
      (Device.narrow, Brightness.light, 2.0),
      (Device.tablet, Brightness.light, 1.0),
    ]) {
      for (final (name, home) in [
        ('start', emptyHome()),
        ('list', startedHome()),
        ('list2', startedHome({_budget, _balance})),
        ('done', startedHome(StartStep.values.toSet())),
        ('back', backHome()),
      ]) {
        server.home = home;
        await shoot(
          tester,
          'home-$name',
          device,
          DashboardScreen(key: UniqueKey(), preferenceUserId: 'demo'),
          brightness: look,
          textScale: scale,
          act: () => settle(tester),
        );
      }
    }
  });
}

Widget app(Widget home) => MaterialApp(
  theme: buildAssetPilotTheme(Brightness.light),
  builder: (_, child) => ApMotionScope(child: child!),
  home: home,
);
