import 'package:flutter/foundation.dart';

import '../transactions/tx_filter.dart' show txUncategorized;
import 'report_currency.dart';
import 'report_model.dart';

/// `GET /api/reports` 的內容，和從裡面算出來的東西。

Map<String, num> _amounts(Object? json) => {
  if (json is Map)
    for (final MapEntry(:key, :value) in json.entries)
      if (value is num) '$key': value,
};

num _num(Object? value) =>
    value is num ? value : num.tryParse('${value ?? ''}') ?? 0;

/// 一個子分類的合計。直接記在父分類的，[id] 是 null。
@immutable
class ReportNode {
  const ReportNode({
    required this.id,
    required this.name,
    required this.color,
    required this.parentId,
    required this.parentName,
    required this.parentColor,
    required this.total,
    required this.direct,
  });

  factory ReportNode.fromJson(Map<String, dynamic> j) {
    String text(String key) => '${j[key] ?? ''}';
    final id = text('categoryId'), parent = text('parentId');
    return ReportNode(
      id: id.isEmpty ? null : id,
      name: text('name'),
      color: text('color'),
      parentId: parent.isNotEmpty
          ? parent
          : id.isNotEmpty
          ? id
          : txUncategorized,
      parentName: text('parentName'),
      parentColor: text('parentColor'),
      total: _num(j['total']),
      direct: j['isOtherGroup'] == true,
    );
  }

  static List<ReportNode> list(Object? json) => [
    if (json is List)
      for (final row in json)
        ReportNode.fromJson((row as Map).cast<String, dynamic>()),
  ];

  final String? id;
  final String name, color, parentId, parentName, parentColor;
  final num total;

  /// 直接記在父分類，沒有選子分類。
  final bool direct;
}

/// 比較的那一段。哪一段由伺服器決定，畫面照回傳的日期寫。
@immutable
class ReportComparison {
  const ReportComparison({
    required this.range,
    required this.through,
    required this.total,
    required this.categories,
  });

  static ReportComparison? fromJson(Object? json) => json is! Map
      ? null
      : ReportComparison(
          range: ReportRange('${json['from']}', '${json['to']}'),
          through: '${json['through']}',
          total: _num(json['total']),
          categories: ReportNode.list(json['categories']),
        );

  final ReportRange range;

  /// 本期實際比到哪一天。
  final String through;
  final num total;
  final List<ReportNode> categories;
}

@immutable
class ReportData {
  const ReportData({
    this.total = 0,
    this.categories = const [],
    this.daily = const {},
    this.monthly = const {},
    this.comparison,
    this.compared = false,
    this.rate,
    this.currencies = const [],
  });

  factory ReportData.fromJson(Map<String, dynamic> json) => ReportData(
    total: _num(json['total']),
    categories: ReportNode.list(json['categoryBreakdown']),
    daily: _amounts(json['dailyMap']),
    monthly: _amounts(json['monthlyMap']),
    comparison: ReportComparison.fromJson(json['comparison']),
    compared: json.containsKey('comparison'),
    rate: ReportRate.fromJson(json['currency']),
    currencies: [
      if (json['availableCurrencies'] case final List list)
        for (final code in list) '$code',
    ],
  );

  final num total;
  final List<ReportNode> categories;
  final Map<String, num> daily, monthly;
  final ReportComparison? comparison;

  /// 伺服器有沒有比較。舊的伺服器沒有這一項，就不提「前一段期間」。
  final bool compared;

  /// 換算用的匯率，和這本帳可以選的幣別。
  final ReportRate? rate;
  final List<String> currencies;

  bool get isEmpty => total == 0 && daily.isEmpty && categories.isEmpty;

  /// 有收支的日子。
  int get recordedDays => daily.length;

  /// 平均每天：只算已經過去的日子，今天以後先記的不算。
  num? dailyAverage(ReportRange range, String today) {
    final until = range.to.compareTo(today) > 0 ? today : range.to;
    if (until.compareTo(range.from) < 0) return null;
    return sumBetween(daily, range.from, until) /
        (daysFrom(range.from, until) + 1);
  }

  /// 比到 [through] 為止的合計。之後先記好的收支不算，才是同樣長的一段。
  num comparableTotal(ReportRange range, String through) =>
      through.compareTo(range.to) >= 0
      ? total
      : sumBetween(daily, range.from, through);

  /// [through] 以後有沒有先記好的收支。有的話分類要另外讀一次才能比。
  bool recordedAfter(ReportRange range, String through) =>
      through.compareTo(range.to) < 0 &&
      daily.keys.any((date) => date.compareTo(through) > 0);
}

// ── 比較的說法 ──────────────────────────────────────────────────

enum ReportThan {
  lastMonthSame,
  lastMonth,
  monthSame,
  month,
  lastYearSame,
  yearSame,
  year,
  months,
  monthsSame,
  days,
}

/// 比較的是哪一段，依伺服器回傳的日期決定，不自己猜。[count] 是月份、年份，或
/// 幾個月、幾天。
({ReportThan than, int count}) describeComparison(
  ReportRange range,
  ReportComparison comparison,
  String today,
) {
  final ReportRange(:from, :to) = comparison.range;
  final through = comparison.through;
  final full = from.endsWith('-01') && to == endOfMonth(to);
  final whole = full && through == endOfMonth(through);
  final year = int.parse(from.substring(0, 4));
  final month = int.parse(from.substring(5, 7));
  final span = monthsIn(ReportRange(range.from, through));
  final rangeYear = int.parse(range.from.substring(0, 4));
  if (range.from.endsWith('-01-01') &&
      from == '${rangeYear - 1}-01-01' &&
      span > 1) {
    return (
      than: to.endsWith('-12-31')
          ? ReportThan.year
          : range.from.substring(0, 4) == today.substring(0, 4)
          ? ReportThan.lastYearSame
          : ReportThan.yearSame,
      count: year,
    );
  }
  if (range.from.endsWith('-01') &&
      from == startOfMonth(range.from, -1) &&
      span == 1) {
    final now = range.from.substring(0, 7) == today.substring(0, 7);
    return (
      than: now
          ? (whole ? ReportThan.lastMonth : ReportThan.lastMonthSame)
          : (whole ? ReportThan.month : ReportThan.monthSame),
      count: month,
    );
  }
  if (range.from.endsWith('-01') &&
      from == startOfMonth(range.from, -span) &&
      !whole) {
    return (than: ReportThan.monthsSame, count: span);
  }
  if (whole) {
    return (than: ReportThan.months, count: monthsIn(comparison.range));
  }
  return (than: ReportThan.days, count: daysFrom(from, to) + 1);
}

// ── 分類 ────────────────────────────────────────────────────────

typedef ReportChild = ({String? id, String name, num total, bool direct});

class ReportGroup {
  ReportGroup(this.id, this.name, this.color);

  final String id, name, color;
  num total = 0;
  final children = <ReportChild>[];

  bool get uncategorized => id == txUncategorized;
}

/// 子分類併成父分類，由大到小。
List<ReportGroup> groupCategories(List<ReportNode> nodes) {
  final groups = <String, ReportGroup>{};
  for (final node in nodes) {
    if (node.total <= 0) continue;
    final group = groups.putIfAbsent(
      node.parentId,
      () => ReportGroup(
        node.parentId,
        node.parentName.isEmpty ? node.name : node.parentName,
        node.parentColor.isEmpty ? node.color : node.parentColor,
      ),
    );
    group.total = clean(group.total + node.total);
    group.children.add((
      id: node.id,
      name: node.name,
      total: node.total,
      direct: node.direct,
    ));
  }
  for (final group in groups.values) {
    group.children.sort((a, b) => b.total.compareTo(a.total));
  }
  return groups.values.toList()..sort((a, b) => b.total.compareTo(a.total));
}

typedef ReportMove = ({
  String id,
  String name,
  num before,
  num after,
  num change,

  /// 裡面同方向變化最大的子分類，沒有就是空字串。
  String child,
});

/// 這一組裡，往 [change] 的方向變化最大的子分類。
String _childOf(ReportGroup? now, ReportGroup? was, num change) {
  final moved = <String, num>{};
  for (final (group, sign) in [(now, 1), (was, -1)]) {
    for (final child in group?.children ?? const <ReportChild>[]) {
      if (child.direct) continue;
      moved[child.name] = (moved[child.name] ?? 0) + sign * child.total;
    }
  }
  var name = '';
  num most = 0;
  for (final MapEntry(:key, :value) in moved.entries) {
    if (value * change > 0 && value.abs() > most) {
      name = key;
      most = value.abs();
    }
  }
  return name;
}

/// 每個父分類的增減，變化最大的在前面。只有其中一段有的分類也算。
List<ReportMove> categoryMoves(
  List<ReportNode> now,
  ReportComparison comparison,
) {
  final after = {for (final group in groupCategories(now)) group.id: group};
  final before = {
    for (final group in groupCategories(comparison.categories)) group.id: group,
  };
  ReportMove move(String id) {
    final own = after[id], was = before[id];
    final change = clean((own?.total ?? 0) - (was?.total ?? 0));
    return (
      id: id,
      name: (own ?? was)!.name,
      before: was?.total ?? 0,
      after: own?.total ?? 0,
      change: change,
      child: _childOf(own, was, change),
    );
  }

  return {...after.keys, ...before.keys}.map(move).toList()
    ..sort((a, b) => b.change.abs().compareTo(a.change.abs()));
}

const _vague = '其他';

/// 名稱是不是只有「其他」，看不出是什麼。
bool isVague(String name) => name == _vague;

/// 「其他」裡面有什麼，最多三個，金額大的在前面。裡面還有一個「其他」時，改寫
/// 它的子分類。結論講到的那一項 [first] 一定排第一個，才找得到。和網頁相同。
List<String> insideOf(Iterable<ReportGroup> groups, [String? first]) {
  final all = [
    for (final group in groups)
      if (isVague(group.name))
        for (final child in group.children)
          if (!child.direct && !isVague(child.name))
            (name: child.name, total: child.total),
    for (final group in groups)
      if (!isVague(group.name)) (name: group.name, total: group.total),
  ]..sort((a, b) => b.total.compareTo(a.total));
  final names = {for (final item in all) item.name}..remove('');
  return [
    if (first != null && names.remove(first)) first,
    ...names,
  ].take(3).toList();
}

/// 主要是哪一類造成的：和總額同方向、變化最大，而且至少占三成。回傳名稱，未分類
/// 是空字串，說不準時是 null。
String? mainReason(num change, List<ReportMove> moves) {
  final top = moves.where((move) => move.change * change > 0).firstOrNull;
  if (top == null || top.change.abs() < change.abs() * .3) return null;
  if (top.name != _vague) return top.name;
  // 「主要是其他」等於沒說，改說裡面的那一項。還是不清楚就不說，不能換成變化比較
  // 小的那一類。
  return top.child.isEmpty || top.child == _vague ? null : top.child;
}
