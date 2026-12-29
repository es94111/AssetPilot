import 'package:assetpilot/screens/stocks/invest_text.dart' show ymd;
import 'package:assetpilot/screens/stocks/plans_tab.dart';
import 'package:assetpilot/screens/stocks/recurring_plan.dart';
import 'package:flutter_test/flutter_test.dart';

import 'invest_rows.dart' as fake;

DateTime? next(
  String start,
  PlanFrequency frequency, {
  String last = '',
  DateTime? boundary,
}) => nextPlanDate(
  lastGenerated: last,
  startDate: start,
  frequency: frequency,
  onOrAfter: boundary,
);

RecurringPlan plan(
  String id,
  String start, {
  String frequency = 'daily',
  String last = '',
  String currency = 'TWD',
  num amount = 1,
  bool active = true,
}) => RecurringPlan.fromJson(
  fake.plan(
    id,
    'dummy-stock',
    'Dummy stock',
    amount,
    start,
    frequency: frequency,
    last: last,
    currency: currency,
    active: active,
  ),
);

void main() {
  final today = DateTime(2026, 12, 24);

  test('ordinary next date keeps pending history and original anchors', () {
    expect(next('0100-01-01', PlanFrequency.daily), DateTime(100));
    expect(
      next('2024-01-31', PlanFrequency.monthly, last: '2025-02-28'),
      DateTime(2025, 3, 31),
    );
    expect(
      next('2024-02-29', PlanFrequency.yearly, last: '2025-02-28'),
      DateTime(2026, 2, 28),
    );
    expect(
      next('2026-12-21', PlanFrequency.weekly, last: '2026-12-24'),
      DateTime(2026, 12, 28),
    );
  });

  test('preview skips old daily history and retains a weekly weekday', () {
    expect(next('0100-01-01', PlanFrequency.daily, boundary: today), today);
    expect(
      next('2020-01-06', PlanFrequency.weekly, boundary: today),
      DateTime(2026, 12, 28),
    );
    expect(
      next(
        '2020-01-06',
        PlanFrequency.weekly,
        boundary: DateTime(2026, 12, 28),
      ),
      DateTime(2026, 12, 28),
    );
  });

  test('preview retains month-end and leap-day anchors', () {
    expect(
      next(
        '0100-01-31',
        PlanFrequency.monthly,
        boundary: DateTime(2025, 2, 28),
      ),
      DateTime(2025, 2, 28),
    );
    expect(
      next('0100-01-31', PlanFrequency.monthly, boundary: DateTime(2025, 3)),
      DateTime(2025, 3, 31),
    );
    expect(
      next('0100-01-30', PlanFrequency.monthly, boundary: DateTime(2025, 3)),
      DateTime(2025, 3, 30),
    );
    expect(
      next('0104-02-29', PlanFrequency.yearly, boundary: DateTime(2025, 3)),
      DateTime(2026, 2, 28),
    );
    expect(
      next('0104-02-29', PlanFrequency.yearly, boundary: DateTime(2028, 2, 29)),
      DateTime(2028, 2, 29),
    );
  });

  test('future start and completed periods cannot move backwards', () {
    expect(
      next('2027-01-10', PlanFrequency.daily, boundary: today),
      DateTime(2027, 1, 10),
    );
    expect(
      next(
        '0100-01-01',
        PlanFrequency.daily,
        last: '2026-12-30',
        boundary: today,
      ),
      DateTime(2026, 12, 31),
    );
    expect(
      next(
        '2024-01-31',
        PlanFrequency.monthly,
        last: '2027-03-31',
        boundary: today,
      ),
      DateTime(2027, 4, 30),
    );
    expect(next('invalid', PlanFrequency.daily, boundary: today), isNull);
  });

  test('jump matches sequential dates on bounded modern histories', () {
    for (final frequency in PlanFrequency.values) {
      for (final start in ['2024-01-31', '2024-02-29', '2024-03-11']) {
        for (final boundary in [
          DateTime(2024, 2, 28),
          DateTime(2024, 2, 29),
          DateTime(2025, 3),
          today,
        ]) {
          var last = '';
          DateTime? sequential;
          for (var step = 0; step < 1200; step++) {
            sequential = next(start, frequency, last: last);
            if (sequential == null || !sequential.isBefore(boundary)) break;
            last = ymd(sequential);
          }
          expect(sequential, isNotNull);
          expect(sequential!.isBefore(boundary), isFalse);
          expect(
            next(start, frequency, boundary: boundary),
            sequential,
            reason: '$start $frequency $boundary',
          );
        }
      }
    }
  });

  test('ten old daily plans retain all thirty forecast days', () {
    expect(
      upcomingCost([
        for (var i = 0; i < 10; i++) plan('old-$i', '0100-01-01'),
      ], today),
      {'TWD': 300},
    );
  });

  test('forecast keeps currencies, progress and exclusive thirty-day end', () {
    expect(
      upcomingCost([
        plan('daily', '0100-01-01'),
        plan('monthly', '0100-01-31', frequency: 'monthly', amount: 2),
        plan(
          'weekly',
          '2020-01-06',
          frequency: 'weekly',
          currency: 'USD',
          amount: 3,
        ),
        plan(
          'yearly',
          '0100-12-25',
          frequency: 'yearly',
          currency: 'USD',
          amount: 7,
        ),
        plan('future', '2027-01-10', currency: 'JPY', amount: 2),
        plan('done-today', '0100-01-01', last: '2026-12-24', currency: 'EUR'),
        plan('end', '2027-01-23', amount: 100),
        plan('done', '0100-01-01', last: '2027-01-22', amount: 100),
        plan('paused', '0100-01-01', currency: 'GBP', active: false),
      ], today),
      {'TWD': 32, 'USD': 19, 'JPY': 26, 'EUR': 29},
    );
  });
}
