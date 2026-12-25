// 規劃區的計算：貸款與目標。
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/screens/plan/loan_math.dart';
import 'package:assetpilot/screens/plan/plan_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixture.dart';

final _today = DateTime(2026, 12, 24);

void main() {
  group('貸款', () {
    test('50 萬、3%、60 期', () {
      final plan = LoanSchedule.of(
        principal: 500000,
        annualRate: 3,
        periods: 60,
      )!;
      expect(plan.monthly.round(), 8984);
      expect(plan.payments, hasLength(60));
      expect(plan.payments.last.balance, 0);
      final principal = plan.payments.fold<num>(0, (s, r) => s + r.principal);
      expect(principal.round(), 500000);
      expect((plan.total - plan.interest).round(), 500000);
    });

    test('零利率每期一樣，算不出來時是 null', () {
      final plan = LoanSchedule.of(
        principal: 12000,
        annualRate: 0,
        periods: 12,
      )!;
      expect((plan.monthly, plan.interest), (1000, 0));
      LoanSchedule? of(num principal, num rate, int periods) => LoanSchedule.of(
        principal: principal,
        annualRate: rate,
        periods: periods,
      );
      expect(of(0, 3, 12), isNull);
      expect(of(1000, 3, 0), isNull);
      expect(of(1000, 3, 601), isNull);
      expect(of(1, 0, 600), isNull);
    });

    test('每個月多還會提早還清，不多還就沒有', () {
      ({int months, num interest})? faster(num extra) => payFaster(
        balance: 500000,
        annualRate: 3,
        monthly: 8984.35,
        extra: extra,
        periodsLeft: 60,
      );
      final result = faster(2000)!;
      expect(result.months, 11);
      expect(result.interest, inInclusiveRange(7000, 8200));
      expect(faster(0), isNull);
    });
  });

  group('目標', () {
    Goal of(
      num target,
      num saved,
      String date, {
      String start = '2026-06-24',
      num shortfall = 0,
    }) => Goal.fromJson(
      goal('g', '旅行', target, saved, date, start: start, shortfall: shortfall),
    );

    test('每個月要存的往上取，不到一個月就是全部', () {
      expect(monthlyNeeded(3000, 10), 3000);
      expect(monthlyNeeded(0, 100), 0);
      final need = of(60000, 45000, '2027-05-24').monthly!;
      expect(need * 151 / daysPerMonth, greaterThanOrEqualTo(15000));
      expect((need - 1) * 151 / daysPerMonth, lessThan(15000));
      expect(of(100, 100, '2027-05-24').monthly, isNull);
      expect(of(100, 50, '2026-11-24').monthly, isNull);
    });

    test('落後超過一個月該存的才提醒，晚幾個月看日曆', () {
      final late = of(300000, 62000, '2027-12-31', shortfall: 37000);
      expect(late.lagging, isTrue);
      expect(late.monthsLate(_today), 12);
      final little = of(300000, 98000, '2027-12-31', shortfall: 1000);
      expect(little.lagging, isFalse);
      expect(little.monthsLate(_today), 0);
    });

    test('剛開始兩週還看不出速度', () {
      final goal = of(60000, 1000, '2027-05-24', start: '2026-12-15');
      expect(goal.pace(_today), isNull);
      expect(goal.pace(DateTime(2026, 12, 29)), isNotNull);
    });

    test('照現在的速度，和網頁用同一組數字', () {
      final file = File('../shared/goal-pace/cases.json').readAsStringSync();
      for (final c in (jsonDecode(file) as List).cast<Map<String, dynamic>>()) {
        final today = DateTime.parse(c['today'] as String);
        final target = c['targetAmount'] as num, saved = c['saved'] as num;
        final goal = Goal.fromJson({
          'targetAmount': target,
          'targetDate': c['targetDate'],
          'startDate': c['startDate'],
          'contributedAmount': saved,
          'remainingAmount': target - saved,
          if (c.containsKey('savedAtStart')) 'savedAtStart': c['savedAtStart'],
          // 落後很多，才會算晚幾個月。
          'behind': true,
          'daysRemaining': 1,
          'shortfallAmount': target * 9,
        });
        final finish = goal.finish(today), gap = c['gap'] as int;
        final name = c['name'] as String;
        expect(goal.pace(today)?.round(), c['pace'], reason: name);
        expect(finish == null ? null : dayText(finish), c['finish']);
        expect(goal.monthsLate(today), gap < 0 ? 0 : gap, reason: name);
      }
    });

    test('試算要幾個月，存不到時不亂說', () {
      expect(monthsToReach(1000, 300), 4);
      expect(monthsToReach(900, 300), 3);
      expect(monthsToReach(0, 0), 0);
      expect(monthsToReach(1000, 0), isNull);
      expect(monthsToReach(1000000, 1), isNull);
    });
  });
}
