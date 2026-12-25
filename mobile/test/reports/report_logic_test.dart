// 報表的算法。例子和網頁的 tests/lib/reportView.test.ts 相同，兩邊的說法才會一樣。
import 'package:assetpilot/screens/reports/report_data.dart';
import 'package:assetpilot/screens/reports/report_links.dart';
import 'package:assetpilot/screens/reports/report_model.dart';
import 'package:assetpilot/screens/reports/report_words.dart';
import 'package:flutter_test/flutter_test.dart';

const today = '2026-12-24';

ReportNode node(String parent, String? id, num total, {String? parentName}) =>
    ReportNode(
      id: id,
      name: id ?? '（其他）',
      color: '#000000',
      parentId: parent,
      parentName: parentName ?? '$parent 名稱',
      parentColor: '#111111',
      total: total,
      direct: id == null,
    );

ReportComparison versus(
  String from,
  String to,
  String through, {
  num total = 0,
  List<ReportNode> categories = const [],
}) => ReportComparison(
  range: ReportRange(from, to),
  through: through,
  total: total,
  categories: categories,
);

void main() {
  test('每個期間代表哪幾天，還沒過完的也算到期末，和首頁相同', () {
    ReportRange at(ReportPeriod period, [String day = today]) =>
        periodRange(period, day);
    expect(
      at(ReportPeriod.thisMonth),
      const ReportRange('2026-12-01', '2026-12-31'),
    );
    expect(
      at(ReportPeriod.lastMonth, '2026-01-31'),
      const ReportRange('2025-12-01', '2025-12-31'),
    );
    expect(
      at(ReportPeriod.last3, '2026-01-31'),
      const ReportRange('2025-11-01', '2026-01-31'),
    );
    expect(
      at(ReportPeriod.last6),
      const ReportRange('2026-07-01', '2026-12-31'),
    );
    expect(
      at(ReportPeriod.thisYear),
      const ReportRange('2026-01-01', '2026-12-31'),
    );
  });

  test('首頁帶來的一整個月，就是本月或上月', () {
    ReportPeriod named(String from, String to) =>
        namedPeriod(ReportRange(from, to), today).period;
    expect(named('2026-12-01', '2026-12-31'), ReportPeriod.thisMonth);
    expect(named('2026-11-01', '2026-11-30'), ReportPeriod.lastMonth);
    expect(named('2026-10-01', '2026-10-31'), ReportPeriod.custom);
  });

  test('往前往後看同樣長的一段，回到常用的期間就用它的名字', () {
    ReportStep? step(
      ReportPeriod period,
      int direction, {
      ReportRange? range,
      String day = today,
    }) => stepRange(period, range ?? periodRange(period, day), day, direction);
    expect(step(ReportPeriod.thisMonth, -1), (
      period: ReportPeriod.lastMonth,
      range: const ReportRange('2026-11-01', '2026-11-30'),
    ));
    expect(step(ReportPeriod.lastMonth, 1)?.period, ReportPeriod.thisMonth);
    expect(step(ReportPeriod.thisMonth, 1), isNull);
    expect(step(ReportPeriod.last3, -1), (
      period: ReportPeriod.custom,
      range: const ReportRange('2026-07-01', '2026-09-30'),
    ));
    expect(
      step(
        ReportPeriod.custom,
        1,
        range: const ReportRange('2026-07-01', '2026-09-30'),
      )?.period,
      ReportPeriod.last3,
    );
    // 年初的「今年」只有幾個月，往前仍然是整個去年。
    expect(
      step(ReportPeriod.thisYear, -1, day: '2026-03-10')?.range,
      const ReportRange('2025-01-01', '2025-12-31'),
    );
    expect(
      step(
        ReportPeriod.custom,
        1,
        range: const ReportRange('2026-12-10', '2026-12-16'),
      )?.range,
      const ReportRange('2026-12-17', '2026-12-23'),
    );
  });

  test('期間的說法', () {
    String when(ReportPeriod period, [ReportRange? range]) =>
        whenText(period, range ?? periodRange(period, today), today);
    expect(when(ReportPeriod.thisMonth), '12 月');
    expect(when(ReportPeriod.last3), '近 3 個月');
    String custom(String from, String to) =>
        when(ReportPeriod.custom, ReportRange(from, to));
    expect(custom('2025-10-01', '2025-10-31'), '2025 年 10 月');
    expect(custom('2025-01-01', '2025-12-31'), '2025 年');
    expect(custom('2026-12-05', '2026-12-05'), '12/5');
    expect(custom('2026-12-02', '2026-12-20'), '12/2–12/20');
    expect(custom('2025-12-30', '2026-01-02'), '2025/12/30–1/2');
  });

  test('比較的是哪一段，照伺服器回傳的日期寫', () {
    String than(String from, String to, ReportComparison comparison) =>
        thanText(ReportRange(from, to), comparison, today);
    expect(
      than('2026-12-01', today, versus('2026-11-01', '2026-11-24', today)),
      '上月同期',
    );
    expect(
      than(
        '2026-11-01',
        '2026-11-30',
        versus('2026-10-01', '2026-10-31', '2026-11-30'),
      ),
      '10 月',
    );
    expect(
      than(
        '2026-10-01',
        '2026-10-15',
        versus('2026-09-01', '2026-09-15', '2026-10-15'),
      ),
      '9 月同期',
    );
    expect(
      than('2026-01-01', today, versus('2025-01-01', '2025-12-24', today)),
      '去年同期',
    );
    expect(
      than(
        '2025-01-01',
        '2025-12-31',
        versus('2024-01-01', '2024-12-31', '2025-12-31'),
      ),
      '2024 年',
    );
    // 一月和十二月比，不要寫成去年。
    expect(
      than(
        '2026-01-01',
        '2026-01-31',
        versus('2025-12-01', '2025-12-31', '2026-01-31'),
      ),
      '12 月',
    );
    expect(
      than(
        '2026-07-01',
        '2026-09-30',
        versus('2026-04-01', '2026-06-30', '2026-09-30'),
      ),
      '前 3 個月',
    );
    expect(
      than('2026-10-01', today, versus('2026-07-01', '2026-09-24', today)),
      '前 3 個月同期',
    );
    expect(
      than(
        '2026-12-10',
        '2026-12-16',
        versus('2026-12-03', '2026-12-09', '2026-12-16'),
      ),
      '前 7 天',
    );
  });

  test('每日的點：這個月畫到月底，還沒到的日子不當成 0', () {
    final points = dailyPoints(
      {'2026-12-05': 100, '2026-12-28': 50},
      periodRange(ReportPeriod.thisMonth, today),
      today,
    );
    expect(points.ids, hasLength(31));
    expect(points.values[4], 100);
    expect(points.values[23], 0);
    expect(points.values[24], isNull);
    expect(points.values[27], 50, reason: '預先記好的照樣看得到');
    expect(
      dailyPoints({}, const ReportRange('2026-12-01', '2026-12-10'), today).ids,
      hasLength(10),
    );
    final months = monthlyPoints(
      {'2026-11': 9},
      const ReportRange('2026-10-01', '2027-01-31'),
      today,
    );
    expect(months.ids, ['2026-10', '2026-11', '2026-12', '2027-01']);
    expect(months.values, [0, 9, 0, null]);
    // 年初的「今年」：每日只畫到這個月底，有先記到三月的就畫到三月底。
    const jan = '2026-01-20';
    final year = periodRange(ReportPeriod.thisYear, jan);
    expect(dailyPoints({}, year, jan).ids.last, '2026-01-31');
    expect(dailyPoints({'2026-03-05': 1}, year, jan).ids.last, '2026-03-31');
    expect(monthlyPoints({}, year, jan).ids, hasLength(12));
    expect(monthlyByDefault(year, jan), isFalse);
    for (final period in [ReportPeriod.thisYear, ReportPeriod.last3]) {
      expect(monthlyByDefault(periodRange(period, today), today), isTrue);
    }
    expect(
      monthlyByDefault(const ReportRange('2027-01-01', '2027-06-30'), today),
      isTrue,
    );
  });

  test('平均每天只算過去的日子', () {
    const data = ReportData(
      total: 340,
      daily: {'2026-12-01': 240, '2026-12-28': 100},
    );
    expect(
      data.dailyAverage(const ReportRange('2026-12-01', '2026-12-31'), today),
      10,
    );
    expect(
      data.dailyAverage(const ReportRange('2027-01-01', '2027-01-31'), today),
      isNull,
    );
  });

  test('子分類併成父分類，由大到小', () {
    final groups = groupCategories([
      node('food', 'lunch', 100),
      node('home', 'rent', 500),
      node('food', null, 450.1),
      node('food', 'zero', 0),
    ]);
    expect(
      [for (final g in groups) (g.id, g.total)],
      [('food', 550.1), ('home', 500)],
    );
    expect(
      [for (final c in groups.first.children) (c.name, c.direct)],
      [('（其他）', true), ('lunch', false)],
    );
  });

  test('變化最大的是「其他」時，說裡面的那一項，不換成變化比較小的那一類', () {
    ReportNode other(String? child, num total) =>
        node('misc', child, total, parentName: '其他');
    ReportComparison compare(List<ReportNode> categories) => versus(
      '2026-11-01',
      '2026-11-24',
      today,
      total: 700,
      categories: categories,
    );
    final gift = categoryMoves([
      other('紅包', 2400),
      other('雜項', 100),
      node('home', '房租', 1850),
    ], compare([other('雜項', 90), node('home', '房租', 0)]));
    expect(
      (gift.first.name, gift.first.change, gift.first.child),
      ('其他', 2410, '紅包'),
    );
    expect(mainReason(4260, gift), '紅包');
    final vague = categoryMoves([
      other(null, 2400),
      node('home', '房租', 1850),
    ], compare([]));
    expect(mainReason(2400, vague), isNull, reason: '直接記在其他，說不出是什麼');
  });

  test('「其他」裡面有什麼：寫得出子分類，結論說的那一項排第一個', () {
    ReportNode other(String? child, num total) =>
        node('misc', child, total, parentName: '其他');
    final groups = groupCategories([
      other('雜項', 900),
      other('禮金/紅包', 700),
      other(null, 5000),
      node('pet', '飼料', 800),
      node('gym', '會費', 300),
    ]);
    expect(insideOf(groups), ['雜項', 'pet 名稱', '禮金/紅包']);
    expect(insideOf(groups, '禮金/紅包'), ['禮金/紅包', '雜項', 'pet 名稱']);
    expect(insideOf(groups, '這一段沒有的'), ['雜項', 'pet 名稱', '禮金/紅包']);
  });

  test('增減用同樣長的一段比，說得出主要是哪一類', () {
    final comparison = versus(
      '2026-11-01',
      '2026-11-24',
      today,
      total: 700,
      categories: [
        node('home', 'rent', 300),
        node('trip', 'hotel', 300),
        node('trip', null, 100),
      ],
    );
    final moves = categoryMoves([
      node('home', 'rent', 500),
      node('food', 'lunch', 550),
    ], comparison);
    expect(
      [for (final m in moves) (m.id, m.change)],
      [('food', 550), ('trip', -400), ('home', 200)],
    );
    expect(mainReason(350, moves), 'food 名稱');
    expect(mainReason(-50, moves), 'trip 名稱');
    expect(mainReason(5000, moves), isNull, reason: '占不到三成就不說是它造成的');
    const data = ReportData(
      total: 1150,
      daily: {'2026-12-01': 1050, '2026-12-28': 100},
    );
    const range = ReportRange('2026-12-01', '2026-12-31');
    expect(data.comparableTotal(range, today), 1050);
    expect(data.recordedAfter(range, today), isTrue);
    expect(
      data.recordedAfter(const ReportRange('2026-12-01', today), today),
      isFalse,
    );
  });

  test('舊的伺服器沒有比較，也可能少幾個欄位', () {
    final data = ReportData.fromJson({'total': 120, 'categoryBreakdown': []});
    expect(data.total, 120);
    expect(data.compared, isFalse);
    expect(data.isEmpty, isFalse);
    expect(ReportData.fromJson({'comparison': null}).compared, isTrue);
  });

  test('看交易的條件和報表相同', () {
    const range = ReportRange('2026-12-01', today);
    final group = groupCategories([
      node('food', 'lunch', 100),
      node('food', null, 50),
    ]).single;
    final all = reportFilter(ReportKind.expense, range, group: group);
    expect((all.categoryId, all.reportShare, all.exact), ('food', true, false));
    final lunch = reportFilter(
      ReportKind.expense,
      range,
      group: group,
      child: group.children.first,
    );
    expect((lunch.categoryId, lunch.exact), ('lunch', false));
    final direct = reportFilter(
      ReportKind.income,
      range,
      group: group,
      child: group.children.last,
    );
    expect(
      (direct.categoryId, direct.exact, direct.reportShare, direct.type),
      ('food', true, false, 'income'),
    );
    expect(direct.copyWith(categoryId: 'home').exact, isFalse);
    final none = groupCategories([node('__uncategorized__', null, 5)]).single;
    expect(
      reportFilter(
        ReportKind.expense,
        range,
        group: none,
        child: none.children.single,
      ).exact,
      isFalse,
    );
  });
}
