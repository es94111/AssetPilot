// 規劃區的各種情況。平常只檢查不溢出、不出錯；要存成圖：
//   AP_SHOTS=/tmp/shots flutter test test/plan/plan_shots_test.dart
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/screens/plan/plan_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart';
import 'fixture.dart';
import 'plan_shell.dart';

const _light = Brightness.light, _dark = Brightness.dark;

typedef _Act = Future<void> Function(WidgetTester tester);

void main() {
  setUpAll(loadSystemFont);

  void shot(
    String name,
    PlanTab tab,
    Device device, {
    Brightness brightness = _light,
    double scale = 1,
    void Function(PlanServer server)? setUp,
    _Act? before,
    _Act? act,
  }) => testWidgets('$name ${device.name} ${brightness.name} $scale', (
    tester,
  ) async {
    final server = PlanServer()..start();
    setUp?.call(server);
    await before?.call(tester);
    await shoot(
      tester,
      name,
      device,
      PlanShell(tab),
      brightness: brightness,
      textScale: scale,
      act: () async {
        await tester.pump(const Duration(seconds: 3)); // 失敗時會重試一次
        await tester.pump(const Duration(milliseconds: 400));
        await act?.call(tester);
      },
    );
  });

  // 一般的一天，三頁都看
  for (final tab in PlanTab.values) {
    for (final (device, brightness, scale) in [
      (Device.iphone, _light, 1.0),
      (Device.iphone, _dark, 1.0),
      (Device.android, _light, 1.0),
      (Device.android, _dark, 1.0),
      (Device.narrow, _light, 1.0),
      (Device.large, _light, 1.0),
      (Device.tablet, _light, 1.0),
      (Device.tablet, _dark, 1.0),
      (padWide, _light, 1.0),
      (phoneWide, _light, 1.0),
      (longIos, _light, 1.0),
      (longIos, _dark, 1.0),
      (longNarrow, _light, 2.0),
    ]) {
      shot(tab.name, tab, device, brightness: brightness, scale: scale);
    }
    shot(
      '${tab.name}-viewer',
      tab,
      longIos,
      before: (tester) => tester.runAsync(
        () => ApiClient.instance.setActiveLedgerId('family', readOnly: true),
      ),
    );
    shot(
      '${tab.name}-failed',
      tab,
      Device.iphone,
      setUp: (s) => s.broken.addAll([
        '/api/home',
        '/api/budgets',
        '/api/recurring',
        '/api/goals',
      ]),
    );
    shot(
      '${tab.name}-offline',
      tab,
      Device.android,
      setUp: (s) => s.down = true,
      before: (_) async => ConnectivityService.instance.isOnline.value = false,
    );
    shot(
      '${tab.name}-hidden',
      tab,
      Device.iphone,
      before: (tester) => tester.runAsync(() => setAmountsHidden(true)),
    );
  }

  // ── 預算 ───────────────────────────────────────────────────

  Json total(num amount, num used, num kept, {int days = 8}) => {
    'total': amount,
    'fixedLeft': kept,
    'left': amount - used - kept,
    'perDay': amount - used - kept > 0
        ? ((amount - used - kept) / days / 10).round() * 10
        : null,
  };
  final budgetCases = <String, void Function(PlanServer s)>{
    'none': (s) {
      s.home['budget'] = null;
      s.budgets.clear();
    },
    'none-copy': (s) {
      s.home['budget'] = null;
      s.budgets
        ..clear()
        ..['2026-11'] = planBudgets();
    },
    'total-only': (s) =>
        s.budgets['2026-12']!.removeWhere((b) => b['categoryId'] != null),
    'lines-only': (s) {
      s.home['budget'] = null;
      s.budgets['2026-12']!.removeWhere((b) => b['categoryId'] == null);
    },
    'over': (s) {
      s.home
        ..['expense'] = 48737
        ..['daily'][20] = 13986
        ..['budget'] = total(45000, 48737, 1200);
      s.budgets['2026-12']![0]['used'] = 48737;
    },
    'will-over': (s) {
      s.home
        ..['expense'] = 44300
        ..['budget'] = total(45000, 44300, 1200);
      s.budgets['2026-12']![0]['used'] = 44300;
    },
    'first-day': (s) {
      s.rules[0]
        ..['lastGenerated'] = '2026-11-05'
        ..['nextDate'] = '2026-12-05';
      s.home
        ..['today'] = '2026-12-01'
        ..['daysLeft'] = 31
        ..['expense'] = 320
        ..['daily'] = [320]
        ..['budget'] = total(45000, 320, 19200, days: 31);
      for (final b in s.budgets['2026-12']!) {
        b['used'] = b['categoryId'] == null || b['categoryId'] == 'food'
            ? 320
            : 0;
      }
    },
    'last-day': (s) => s.home
      ..['today'] = '2026-12-31'
      ..['daysLeft'] = 1
      ..['budget'] = total(45000, 35237, 0, days: 1),
    'nine-digits': (s) {
      s.home
        ..['expense'] = 235237000
        ..['budget'] = total(450000000, 235237000, 1200);
      for (final b in s.budgets['2026-12']!) {
        b['amount'] = (b['amount'] as num) * 40000 + 123;
        b['used'] = (b['used'] as num) * 40000 + 77;
      }
    },
    'twenty': (s) {
      s.categories = [
        ...planCategories,
        for (var i = 0; i < 20; i++) category('x$i', '分類 ${i + 1}'),
      ];
      s.budgets['2026-12']!.addAll([
        for (var i = 0; i < 20; i++)
          budget('x$i', 'x$i', 1000 + i * 250, 137 * i),
      ]);
    },
    'long-name': (s) => s.categories = [
      for (final c in planCategories)
        c['parentId'] == '' && c['type'] == 'expense'
            ? {...c, 'name': '${c['name']}和其他很長很長很長的分類名稱'}
            : c,
    ],
    'viewer-empty': (s) {
      s.home['budget'] = null;
      s.budgets.clear();
    },
  };
  for (final MapEntry(:key, :value) in budgetCases.entries) {
    shot(
      'budget-$key',
      PlanTab.budget,
      longIos,
      setUp: value,
      before: key.startsWith('viewer')
          ? (tester) => tester.runAsync(
              () => ApiClient.instance.setActiveLedgerId(
                'family',
                readOnly: true,
              ),
            )
          : null,
    );
  }
  for (final key in ['nine-digits', 'long-name', 'over']) {
    shot(
      'budget-$key',
      PlanTab.budget,
      longNarrow,
      scale: 2,
      setUp: budgetCases[key],
    );
    shot(
      'budget-$key',
      PlanTab.budget,
      Device.narrow,
      setUp: budgetCases[key],
      brightness: _dark,
    );
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump(const Duration(milliseconds: 500));
  }

  Finder label(String key, [Json vars = const {}]) =>
      find.text(trKey(key, vars));

  shot(
    'budget-past',
    PlanTab.budget,
    longIos,
    setUp: (s) => s.budgets['2026-11'] = [
      for (final b in planBudgets())
        {...b, 'used': (b['used'] as num) * .93 ~/ 1},
    ],
    act: (tester) =>
        tap(tester, find.byTooltip(trKey('dashboardFiltersPreviousMonth'))),
  );
  for (final (device, scale) in [(Device.iphone, 1.0), (Device.narrow, 2.0)]) {
    shot(
      'budget-line',
      PlanTab.budget,
      device,
      scale: scale,
      act: (tester) async {
        // 字很大時，第一個分類在畫面外面，捲到才會建立。
        await tester.scrollUntilVisible(
          find.text('餐飲'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tap(tester, find.text('餐飲').first);
      },
    );
    shot(
      'budget-edit',
      PlanTab.budget,
      device,
      scale: scale,
      act: (tester) => tap(tester, label('uiAppPlanAdjust').first),
    );
    for (final (step, name) in ['scope', 'amounts', 'check'].indexed) {
      shot(
        'setup-$name',
        PlanTab.budget,
        device,
        scale: scale,
        setUp: budgetCases['none'],
        act: (tester) async {
          await tap(tester, label('uiAppPlanSetUp'));
          await tap(tester, label('uiAppPlanScopeAll'));
          if (step > 0) await tap(tester, label('uiAppPlanNext'));
          if (step > 1) await tap(tester, label('uiAppPlanNext'));
        },
      );
    }
  }
  shot(
    'setup-amounts',
    PlanTab.budget,
    Device.tablet,
    act: (tester) async {
      await tap(tester, label('uiAppPlanAdjustAll', {'month': 12}));
      await tap(tester, label('uiAppPlanNext'));
    },
  );
  shot(
    'budget-delete',
    PlanTab.budget,
    Device.iphone,
    act: (tester) async {
      await tap(tester, find.text('餐飲').first);
      await tap(tester, label('uiAppPlanDeleteThis'));
    },
  );

  // ── 固定收支 ───────────────────────────────────────────────

  final recurringCases = <String, void Function(PlanServer s)>{
    'missed': (s) => s.rules.addAll(missedRules()),
    'none': (s) => s.rules = [],
    'suggested': (s) => s.suggestions = [
      {
        'type': 'expense',
        'amount': 299,
        'suggestedAmount': 299,
        'currency': 'TWD',
        'fxRate': '1',
        'categoryId': 'stream',
        'categoryName': '影音訂閱',
        'accountId': 'card',
        'accountName': '現金回饋卡',
        'frequency': 'monthly',
        'occurrences': 4,
        'suggestedStartDate': '2027-01-08',
        'sampleNote': '音樂訂閱',
        'signature': 's1',
      },
    ],
    'many': (s) => s.rules = [
      for (var i = 0; i < 20; i++)
        rule(
          'm$i',
          '很長很長很長很長的固定支出名稱第 ${i + 1} 筆',
          123456789,
          'rent',
          'bank',
          '2026-01-${(i + 1).toString().padLeft(2, '0')}',
          last: '2026-12-01',
          next: '2027-01-${(i + 1).toString().padLeft(2, '0')}',
        ),
    ],
  };
  for (final MapEntry(:key, :value) in recurringCases.entries) {
    shot('recurring-$key', PlanTab.recurring, longIos, setUp: value);
  }
  for (final (device, brightness, scale) in [
    (longNarrow, _light, 2.0),
    (longIos, _dark, 1.0),
    (padWide, _light, 1.0),
  ]) {
    shot(
      'recurring-missed',
      PlanTab.recurring,
      device,
      brightness: brightness,
      scale: scale,
      setUp: recurringCases['missed'],
    );
  }
  for (final (device, scale) in [(longIos, 1.0), (longNarrow, 2.0)]) {
    shot(
      'recurring-missed-sheet',
      PlanTab.recurring,
      device,
      scale: scale,
      setUp: recurringCases['missed'],
      act: (tester) => tap(tester, find.text('外送訂閱')),
    );
    shot(
      'recurring-missed-left',
      PlanTab.recurring,
      device,
      scale: scale,
      setUp: (s) {
        s.rules.addAll(missedRules());
        s.unpostable.add('m2');
      },
      act: (tester) => tap(tester, label('uiRecurringCatchUp')),
    );
    shot(
      'recurring-sheet',
      PlanTab.recurring,
      device,
      scale: scale,
      act: (tester) => tap(tester, find.text('ChatGPT Plus')),
    );
    shot(
      'recurring-new',
      PlanTab.recurring,
      device,
      scale: scale,
      act: (tester) => tap(tester, find.byKey(const ValueKey('plan-add'))),
    );
    shot(
      'recurring-edit-fx',
      PlanTab.recurring,
      device,
      scale: scale,
      act: (tester) async {
        await tap(tester, find.text('ChatGPT Plus'));
        await tap(tester, label('commonEdit'));
      },
    );
  }
  shot(
    'recurring-fix',
    PlanTab.recurring,
    longIos,
    act: (tester) => tap(tester, label('uiAppPlanFix')),
  );
  shot(
    'recurring-missing',
    PlanTab.recurring,
    longIos,
    act: (tester) async {
      await tap(tester, find.byKey(const ValueKey('plan-add')));
      await tap(tester, find.byKey(const ValueKey('plan-save')));
    },
  );

  // ── 目標與貸款 ─────────────────────────────────────────────

  final goalCases = <String, void Function(PlanServer s)>{
    'none': (s) {
      s.goals = [];
      s.loans = [];
    },
    'odd': (s) {
      s.goals = [
        goal('o1', '沒有連結的目標', 50000, 0, '2027-06-30', accountId: null),
        goal('o2', '日期已經過了的目標', 50000, 32000, '2026-11-30'),
        goal('o3', '很長很長很長很長很長很長很長的目標名稱', 900000000, 123456789, '2035-06-30'),
      ];
      s.loans = [
        loan(
          'p1',
          '算不出來的貸款',
          1000,
          100,
          600,
          '2026-01-05',
          elapsed: 0,
          last: '2075-12-05',
        )..['scheduleValid'] = false,
        loan(
          'p2',
          '學貸',
          240000,
          1.15,
          12,
          '2025-01-05',
          elapsed: 12,
          last: '2025-12-05',
        ),
        loan(
          'p3',
          '三十年房貸',
          900000000,
          2.185,
          360,
          '2026-12-28',
          elapsed: 0,
          next: '2026-12-28',
          last: '2056-11-28',
        ),
      ];
    },
  };
  for (final MapEntry(:key, :value) in goalCases.entries) {
    shot('goals-$key', PlanTab.goals, longIos, setUp: value);
  }
  shot(
    'goals-odd',
    PlanTab.goals,
    longNarrow,
    scale: 2,
    setUp: goalCases['odd'],
  );
  for (final (device, brightness, scale) in [
    (longIos, _light, 1.0),
    (Device.iphone, _dark, 1.0),
    (longNarrow, _light, 2.0),
    (padWide, _light, 1.0),
  ]) {
    shot(
      'goal-detail',
      PlanTab.goals,
      device,
      brightness: brightness,
      scale: scale,
      act: (tester) => tap(tester, find.text('換車頭期款')),
    );
    shot(
      'loan-detail',
      PlanTab.goals,
      device,
      brightness: brightness,
      scale: scale,
      act: (tester) => tap(tester, find.text('車貸')),
    );
  }
  for (final (device, scale) in [(longIos, 1.0), (longNarrow, 2.0)]) {
    shot(
      'goal-new',
      PlanTab.goals,
      device,
      scale: scale,
      act: (tester) => tap(tester, label('uiAppPlanAddGoal')),
    );
    shot(
      'loan-edit',
      PlanTab.goals,
      device,
      scale: scale,
      act: (tester) async {
        await tap(tester, find.text('車貸'));
        await tap(tester, find.byTooltip(trKey('commonEdit')));
      },
    );
  }

  // 這兩個型別只是用來確認測試資料讀得懂。
  test('fixture parses', () {
    expect(planRules().map(Recurring.fromJson).length, 8);
    expect(planCategories.map(Category.fromJson).length, 17);
  });
}
