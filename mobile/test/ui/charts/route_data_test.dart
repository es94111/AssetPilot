import 'dart:math' as math;

import 'package:assetpilot/ui/charts/route_data.dart';
import 'package:flutter_test/flutter_test.dart';

ApRouteData month(
  List<num> daily, {
  int? today,
  num? budget,
  num fixed = 0,
  Map<int, num> days = const {},
  List<num> previous = const [],
  num? previousExpense,
  int m = 12,
}) => ApRouteData(
  year: 2026,
  month: m,
  daily: daily,
  today: today,
  budget: budget,
  fixedLeft: fixed,
  fixedByDay: days,
  previousDaily: previous,
  previousExpense: previousExpense,
);

void main() {
  test('線照數字畫，計畫的終點剛好是預算', () {
    final g = ApRouteGeometry(
      month(
        [100, 200, 300],
        today: 3,
        budget: 3100,
        fixed: 500,
        days: {10: 300},
      ),
      310,
      100,
    );
    expect(g.top, 3100);
    expect(g.flown.points.length, 4);
    expect(g.flown.points.last.dx, 30);
    expect(g.flown.points.last.dy, closeTo(100 - 600 / 31, 1e-6));
    expect(g.plan!.points.first, g.flown.points.last);
    expect(g.plan!.points.last.dx, 310);
    expect(g.plan!.points.last.dy, closeTo(0, 1e-6));
    expect(g.target!.dy, 0);
    expect(g.budgetY, isNull);
    // 10 號扣固定支出，那天升得比前一天多
    final p = g.plan!.points;
    expect(p[6].dy - p[7].dy, greaterThan((p[5].dy - p[6].dy) * 2));
  });

  test('1 號只有一天，飛機停在底線上方，不壓到長條', () {
    final g = ApRouteGeometry(month([0], today: 1, budget: 1000), 310, 100);
    expect(g.plane!.dx, 10);
    expect(g.plane!.dy, 88);
    expect(g.tilt, lessThan(0));
    final empty = ApRouteGeometry(month([], today: 1), 310, 100);
    expect(empty.plane!.dy, 88);
    expect(empty.plan, isNull);
  });

  test('沒有預算就沒有點線與終點；沒有上個月就不比較', () {
    final d = month([100, 50], today: 2);
    final g = ApRouteGeometry(d, 310, 100);
    expect([g.plan, g.target, g.budgetY, g.previous], everyElement(isNull));
    expect([d.left, d.versus], everyElement(isNull));
    expect(month([1], today: 1, budget: 0).limit, isNull);
  });

  test('超出預算時畫預算線，飛機在線的上方', () {
    final d = month([900, 400], today: 2, budget: 1000, fixed: 100);
    final g = ApRouteGeometry(d, 310, 100);
    expect(d.over, isTrue);
    expect(d.left, -400);
    expect(g.target, isNull);
    expect(g.plane!.dy, lessThan(g.budgetY!));
    // 固定支出還會往上加
    expect(g.plan!.points.last.dy, lessThan(g.plane!.dy));
  });

  test('加上固定支出才會超出：還沒越線，但終點在預算線上方', () {
    final d = month([900], today: 1, budget: 1000, fixed: 300);
    final g = ApRouteGeometry(d, 310, 100);
    expect(d.over, isFalse);
    expect(d.left, -200);
    expect(g.plan!.points.last.dy, lessThan(g.budgetY!));
  });

  test('過去的月份沒有飛機，線走到月底，比整個月', () {
    final d = month(
      List.filled(30, 10),
      m: 11,
      budget: 500,
      fixed: 99,
      previous: List.filled(31, 9),
    );
    final g = ApRouteGeometry(d, 300, 100);
    expect(g.plane, isNull);
    expect(g.plan, isNull);
    expect(g.flown.points.last.dx, 300);
    expect(g.budgetY, isNotNull);
    expect(d.kept, 0);
    expect(d.versus, 300 - 279);
  });

  test('比上月同期：比到同一天，伺服器有給就用伺服器的', () {
    expect(month([5, 5], today: 2, previous: [3, 3, 99]).versus, 4);
    expect(
      month([5, 5], today: 2, previous: [3, 3], previousExpense: 20).versus,
      -10,
    );
    // 上個月只有 28 天，比到它的月底
    expect(
      month(
        List.filled(31, 1),
        today: 31,
        m: 3,
        previous: List.filled(28, 1),
      ).versus,
      3,
    );
  });

  test('上個月天數比較多時，線不會超出右邊', () {
    final g = ApRouteGeometry(
      month([1], today: 1, m: 2, previous: List.filled(31, 1)),
      280,
      100,
    );
    expect(g.previous!.points.last.dx, 280);
  });

  test('付房租那天機頭也不會垂直', () {
    final g = ApRouteGeometry(month([1, 1, 90000], today: 3), 310, 100);
    expect(g.tilt.abs(), lessThanOrEqualTo(32 * math.pi / 180 + 1e-9));
  });

  test('月底那天沒有點線，仍標出預算', () {
    final g = ApRouteGeometry(
      month(List.filled(31, 10), today: 31, budget: 1000),
      310,
      100,
    );
    expect(g.plan, isNull);
    expect(g.target!.dy, 0);
    expect(g.plane!.dx, 310);
  });
}
