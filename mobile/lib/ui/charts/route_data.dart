// 航線的資料與座標計算，不碰畫面。
import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart' show immutable, listEquals, mapEquals;

import 'chart_scale.dart';

/// 首頁航線要的數字，對應 `/api/home`。
@immutable
class ApRouteData {
  const ApRouteData({
    required this.year,
    required this.month,
    required this.daily,
    this.today,
    this.previousDaily = const [],
    this.previousExpense,
    this.budget,
    this.fixedLeft = 0,
    this.later = 0,
    this.fixedByDay = const {},
    this.income,
  });

  final int year, month;

  /// 每天的支出，第一個是 1 號。本月到今天為止，過去的月份到月底。
  final List<num> daily;

  /// 今天是幾號；過去的月份是 null，圖上就沒有飛機。
  final int? today;

  /// 上個月整月每天的支出。沒有資料就給空的，不畫虛線也不比較。
  final List<num> previousDaily;

  /// 上月同期的支出（伺服器的 `previous.expense`）。沒給就用 [previousDaily] 算。
  final num? previousExpense;

  /// 總預算；沒有設定是 null。
  final num? budget;

  /// 到月底以前還沒扣的固定支出。
  final num fixedLeft;

  /// 日期在今天以後、已經先記好的支出，不在 [daily] 裡。錢不能再花，所以和固定支出
  /// 一起留著；文字算在「已花」。
  final num later;

  /// 知道扣款日的固定支出：幾號 → 金額，點線會在那天往上走一階。
  /// 加起來比 [fixedLeft] 少時，其餘平均放進剩下的日子。
  final Map<int, num> fixedByDay;

  /// 收入，沒有預算時寫在已花旁邊。結餘已經是最大的那個數字，不寫兩次。
  final num? income;

  int get daysInMonth => DateTime(year, month + 1, 0).day;
  bool get current => today != null;

  /// 線畫到哪一天。
  int get lastDay => math.max(1, math.min(today ?? daysInMonth, daysInMonth));

  double? get limit =>
      budget == null || budget! <= 0 ? null : budget!.toDouble();

  /// 每天的累積，長度一定是 [lastDay]。
  List<double> get cum => cumulative([
    for (var i = 0; i < lastDay; i++) i < daily.length ? daily[i] : 0,
  ]);

  double get spent => cum.last;
  double get kept => current ? math.max(0, (fixedLeft + later).toDouble()) : 0;

  /// 扣掉已花與固定支出後剩多少，可以是負的。
  double? get left => limit == null ? null : limit! - spent - kept;
  bool get over => limit != null && spent > limit!;

  bool get hasPrevious => previousDaily.isNotEmpty;
  int get previousMonth => month == 1 ? 12 : month - 1;

  /// 上個月到第幾天為止的累積；上個月沒有那一天就到月底。
  double previousAt(int day) =>
      cumulative(previousDaily.take(math.min(day, previousDaily.length)))
          .lastOrNull ??
      0;

  /// 比上月同期多花（正）或少花（負）；過去的月份比整個月。
  double? get versus {
    if (!hasPrevious && previousExpense == null) return null;
    return spent -
        (previousExpense?.toDouble() ??
            previousAt(current ? lastDay : previousDaily.length));
  }

  @override
  bool operator ==(Object other) =>
      other is ApRouteData &&
      other.year == year &&
      other.month == month &&
      other.today == today &&
      other.previousExpense == previousExpense &&
      other.budget == budget &&
      other.fixedLeft == fixedLeft &&
      other.later == later &&
      other.income == income &&
      listEquals(other.daily, daily) &&
      listEquals(other.previousDaily, previousDaily) &&
      mapEquals(other.fixedByDay, fixedByDay);

  @override
  int get hashCode => Object.hash(
    year,
    month,
    today,
    budget,
    fixedLeft,
    later,
    income,
    Object.hashAll(daily),
    Object.hashAll(previousDaily),
  );
}

/// 航線在畫面上的位置。原點在左上，底線是 [height]。
class ApRouteGeometry {
  ApRouteGeometry(this.data, this.width, this.height, {this.runway = 12}) {
    final d = data, days = d.daysInMonth;
    final before = d.hasPrevious
        ? cumulative(d.previousDaily.take(days))
        : const <double>[];
    final forecast = d.limit == null ? d.spent : d.spent + d.kept;
    final highest = [
      d.spent,
      forecast,
      d.limit ?? 0,
      ...before,
    ].reduce(math.max);
    // 預算就是最高點時貼齊頂端，其他情況上面留一點給標籤
    top = highest <= 0
        ? 1
        : highest == d.limit
        ? highest
        : highest * 1.1;

    flown = ApCurve([
      Offset(0, height),
      for (final (i, v) in d.cum.indexed) Offset(x(i + 1), y(v)),
    ]);
    previous = before.isEmpty
        ? null
        : ApCurve([
            Offset(0, height),
            for (final (i, v) in before.indexed) Offset(x(i + 1), y(v)),
          ]);
    plan = _plan();
    if (d.current) {
      final at = flown.points.last;
      plane = Offset(at.dx, math.min(at.dy, height - runway));
      tilt = _tilt();
    }
  }

  final ApRouteData data;
  final double width, height;

  /// 飛機最低停在底線上方多少，才不會壓進預算長條。
  final double runway;

  /// 圖頂端代表的金額。
  late final double top;
  late final ApCurve flown;
  late final ApCurve? previous;

  /// 今天到月底的點線；沒有預算、已到月底或是過去的月份時是 null。
  late final ApCurve? plan;
  Offset? plane;

  /// 機頭的角度（弧度），負的是往上。
  double tilt = 0;

  double x(num day) => dayToX(day, data.daysInMonth, width);
  double y(num value) =>
      (height - math.max(0, value) / top * height).clamp(0, height);

  /// 終點的圓圈：照計畫飛就剛好到預算。
  Offset? get target => data.current && data.limit != null && data.left! >= 0
      ? Offset(width, y(data.limit!))
      : null;

  /// 預算的水平線，超出、快要超出或過去的月份才畫。
  double? get budgetY =>
      data.limit != null && target == null ? y(data.limit!) : null;

  ApCurve? _plan() {
    final d = data, days = d.daysInMonth, from = d.lastDay;
    if (!d.current || d.limit == null || from >= days) return null;
    final free = math.max(0.0, d.left!);
    if (free <= 0 && d.kept <= 0) return null;
    final known = <int, double>{};
    var named = 0.0;
    for (final e in d.fixedByDay.entries) {
      if (e.key <= from || e.key > days || e.value <= 0) continue;
      final v = math.min(e.value.toDouble(), d.kept - named);
      known[e.key] = v;
      named += v;
    }
    final spread = free + d.kept - named;
    var stepped = 0.0;
    return ApCurve([
      for (var day = from; day <= days; day++)
        Offset(
          x(day),
          y(
            d.spent +
                spread * (day - from) / (days - from) +
                (stepped += known[day] ?? 0),
          ),
        ),
    ]);
  }

  // 機頭朝接下來兩天的方向；沒有點線時看最近三天。角度有上下限，付房租那天不會變成垂直。
  double _tilt() {
    final ahead = plan;
    final Offset a, b;
    if (ahead != null && ahead.points.length > 1) {
      a = ahead.points.first;
      b = ahead.points[math.min(2, ahead.points.length - 1)];
    } else {
      final p = flown.points;
      b = p.last;
      a = p[math.max(0, p.length - 4)];
    }
    final angle = math.atan2(b.dy - a.dy, b.dx - a.dx);
    return angle.clamp(-32 * math.pi / 180, 10 * math.pi / 180);
  }
}
