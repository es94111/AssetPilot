import 'package:flutter/foundation.dart';

/// 報表的計算：期間、和哪一段比、每日與每月。算法和網頁的
/// `components/features/reports/model.ts` 相同，兩邊用同一組例子測試。
///
/// 日期都是 `2026-12-24` 這種字串，可以直接比大小，也不會受時區影響。

enum ReportKind { expense, income }

enum ReportPeriod { thisMonth, lastMonth, last3, last6, thisYear, custom }

@immutable
class ReportRange {
  const ReportRange(this.from, this.to);

  final String from, to;

  @override
  bool operator ==(Object other) =>
      other is ReportRange && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);

  @override
  String toString() => '$from..$to';
}

// ── 日期 ────────────────────────────────────────────────────────

DateTime dayOf(String date) => DateTime.utc(
  int.parse(date.substring(0, 4)),
  int.parse(date.substring(5, 7)),
  int.parse(date.substring(8, 10)),
);

String isoDay(DateTime day) =>
    '${'${day.year}'.padLeft(4, '0')}-${'${day.month}'.padLeft(2, '0')}-'
    '${'${day.day}'.padLeft(2, '0')}';

String addDays(String date, int days) {
  final day = dayOf(date);
  return isoDay(DateTime.utc(day.year, day.month, day.day + days));
}

String startOfMonth(String date, [int months = 0]) {
  final day = dayOf(date);
  return isoDay(DateTime.utc(day.year, day.month + months));
}

String endOfMonth(String date, [int months = 0]) {
  final day = dayOf(date);
  return isoDay(DateTime.utc(day.year, day.month + months + 1, 0));
}

int daysFrom(String from, String to) =>
    dayOf(to).difference(dayOf(from)).inDays;

int _monthIndex(String date) => dayOf(date).year * 12 + dayOf(date).month - 1;

int monthsIn(ReportRange range) =>
    _monthIndex(range.to) - _monthIndex(range.from) + 1;

// ── 期間 ────────────────────────────────────────────────────────

/// 一個選項代表哪幾天。[today] 是帳本時區的今天。
///
/// 還沒過完的期間也算到期末：先記好的房租、保費和首頁一樣算進去，同一句
/// 「12 月花了」才會是同一個數字。平均每天和比較另外只算到今天。
/// 自訂的期間另外存，不從這裡算。
ReportRange periodRange(ReportPeriod period, String today) => switch (period) {
  ReportPeriod.lastMonth => ReportRange(
    startOfMonth(today, -1),
    endOfMonth(today, -1),
  ),
  ReportPeriod.last3 => ReportRange(startOfMonth(today, -2), endOfMonth(today)),
  ReportPeriod.last6 => ReportRange(startOfMonth(today, -5), endOfMonth(today)),
  ReportPeriod.thisYear => ReportRange(
    '${today.substring(0, 4)}-01-01',
    '${today.substring(0, 4)}-12-31',
  ),
  ReportPeriod.thisMonth ||
  ReportPeriod.custom => ReportRange(startOfMonth(today), endOfMonth(today)),
};

/// 從 1 日開始，到某個月的最後一天（或今天）為止，是幾個月。不是整月就是 0。
int _wholeMonths(ReportRange range, String today) =>
    range.from.endsWith('-01') &&
        (range.to == endOfMonth(range.to) || range.to == today)
    ? monthsIn(range)
    : 0;

typedef ReportStep = ({ReportPeriod period, ReportRange range});

/// 剛好是常用的期間就用它的名字，日子往前走時才會跟著換。
ReportStep namedPeriod(ReportRange range, String today) {
  for (final period in ReportPeriod.values) {
    if (period == ReportPeriod.custom) continue;
    if (periodRange(period, today) == range) {
      return (period: period, range: range);
    }
  }
  return (period: ReportPeriod.custom, range: range);
}

/// 往前（-1）或往後（1）看同樣長的一段：整月移動月數，今年移動一年，其他移動
/// 天數。還沒到的期間是 null。
ReportStep? stepRange(
  ReportPeriod period,
  ReportRange range,
  String today,
  int direction,
) {
  final year = range.from.substring(0, 4);
  final months =
      period == ReportPeriod.thisYear ||
          range == ReportRange('$year-01-01', '$year-12-31')
      ? 12
      : _wholeMonths(range, today);
  final days = daysFrom(range.from, range.to) + 1;
  final from = months > 0
      ? startOfMonth(range.from, months * direction)
      : addDays(range.from, days * direction);
  if (from.compareTo(today) > 0) return null;
  final to = months > 0
      ? endOfMonth(from, months - 1)
      : addDays(from, days - 1);
  return namedPeriod(ReportRange(from, to), today);
}

/// 期間要怎麼說。
enum ReportWhen {
  last3,
  last6,
  thisYear,
  day,
  dayOfYear,
  month,
  monthOfYear,
  year,
  range,
}

ReportWhen describeRange(ReportPeriod period, ReportRange range, String today) {
  final (from, to) = (range.from, range.to);
  if (period == ReportPeriod.last3) return ReportWhen.last3;
  if (period == ReportPeriod.last6) return ReportWhen.last6;
  if (period == ReportPeriod.thisYear) return ReportWhen.thisYear;
  final year = from.substring(0, 4);
  final now = year == today.substring(0, 4);
  if (from == to) return now ? ReportWhen.day : ReportWhen.dayOfYear;
  if (monthsIn(range) == 1 && _wholeMonths(range, today) > 0) {
    return now ? ReportWhen.month : ReportWhen.monthOfYear;
  }
  if (range == ReportRange('$year-01-01', '$year-12-31')) {
    return ReportWhen.year;
  }
  return ReportWhen.range;
}

// ── 每日、每月 ──────────────────────────────────────────────────

/// 小數相加會多出很小的尾數，留六位就好。
num clean(num value) => num.parse(value.toStringAsFixed(6));

num sumOf(Iterable<num> values) =>
    clean(values.fold<num>(0, (total, value) => total + value));

num sumBetween(Map<String, num> map, String from, String to) => sumOf([
  for (final MapEntry(key: date, value: amount) in map.entries)
    if (date.compareTo(from) >= 0 && date.compareTo(to) <= 0) amount,
]);

typedef ReportPoints = ({List<String> ids, List<num?> values});

/// 每一天的金額。還沒到又沒有紀錄的日子是 null，不是 0。「今年」只畫到這個月底，
/// 再晚有先記好的就畫到那個月底。
ReportPoints dailyPoints(
  Map<String, num> map,
  ReportRange range,
  String today,
) {
  final end = endOfMonth(
    map.keys.fold(today, (a, b) => b.compareTo(a) > 0 ? b : a),
  );
  final trim = range.from.compareTo(today) <= 0 && range.to.compareTo(end) > 0;
  final last = trim ? end : range.to;
  final ids = [
    for (var i = 0; i <= daysFrom(range.from, last); i++)
      addDays(range.from, i),
  ];
  return (
    ids: ids,
    values: [
      for (final id in ids) map[id] ?? (id.compareTo(today) > 0 ? null : 0),
    ],
  );
}

ReportPoints monthlyPoints(
  Map<String, num> map,
  ReportRange range,
  String today,
) {
  final ids = [
    for (var i = 0; i < monthsIn(range); i++)
      startOfMonth(range.from, i).substring(0, 7),
  ];
  return (
    ids: ids,
    values: [
      for (final id in ids)
        map[id] ?? (id.compareTo(today.substring(0, 7)) > 0 ? null : 0),
    ],
  );
}

/// 沒有指定時：看兩個月以上用每月，否則用每日。年初的「今年」只過了幾天，看每日。
bool monthlyByDefault(ReportRange range, String today) {
  final end = endOfMonth(today);
  final trim = range.from.compareTo(today) <= 0 && range.to.compareTo(end) > 0;
  final until = trim ? end : range.to;
  return monthsIn(ReportRange(range.from, until)) > 1 &&
      daysFrom(range.from, until) > 62;
}

({String id, num amount})? biggest(ReportPoints points) {
  ({String id, num amount})? best;
  for (final (i, id) in points.ids.indexed) {
    final amount = points.values[i] ?? 0;
    if (amount > (best?.amount ?? 0)) best = (id: id, amount: amount);
  }
  return best;
}
