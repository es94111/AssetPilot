// 刻度、座標與分級的計算，不碰畫面，全部可以單獨測試。
import 'dart:math' as math;
import 'dart:ui' show Offset, Path;

/// 把資料值對應到畫面座標的直線比例尺。
class ApScale {
  const ApScale(this.from, this.to, this.start, this.end);

  /// 資料的起點與終點。
  final double from, to;

  /// 對應的畫面座標。y 軸通常是 `start = 底`、`end = 頂`。
  final double start, end;

  double call(num value) => to == from
      ? (start + end) / 2
      : start + (value - from) / (to - from) * (end - start);
}

/// 一條軸：範圍與要標出來的整齊刻度。
class ApTicks {
  const ApTicks(this.from, this.to, this.values, this.step);
  final double from, to, step;
  final List<double> values;
}

/// 每格的大小只用 1、2、2.5、5 乘上 10 的次方。
double niceStep(double span, int count, {double minStep = 0}) {
  if (!span.isFinite || span <= 0) return math.max(1, minStep);
  final rough = span / math.max(1, count);
  final power = math.pow(10, (math.log(rough) / math.ln10).floor()).toDouble();
  final step = [
    1.0,
    2.0,
    2.5,
    5.0,
    10.0,
  ].map((m) => m * power).firstWhere((s) => s >= rough * (1 - 1e-9));
  return math.max(step, minStep);
}

/// 去掉 0.1 + 0.2 這種浮點尾數。
double _clean(double value) => double.parse(value.toStringAsPrecision(12));

/// 包住全部資料的刻度：最高的長條不會超出最上面那一條線。
///
/// 規則和網頁 `lib/chartScale.ts` 的 `niceTicks` 相同，兩邊用
/// `shared/design/tick-cases.json` 同一份例子測試。[zero] 是從 0 開始，
/// [integer] 是刻度只能是整數（台幣）。
List<double> wholeTicks(
  num low,
  num high, {
  int count = 4,
  bool zero = false,
  bool integer = false,
}) {
  var min = math.min(low, high).toDouble();
  var max = math.max(low, high).toDouble();
  if (!min.isFinite || !max.isFinite) return const [0, 1];
  if (zero) {
    min = math.min(0, min);
    max = math.max(0, max);
  }
  if (min == max) {
    final room = min == 0 ? 1.0 : min.abs() * 0.05;
    if (!zero) min -= room;
    max += room;
  }
  final rough = (max - min) / math.max(1, count);
  final power = math.pow(10, (math.log(rough) / math.ln10).floor()).toDouble();
  var step = _clean(
    [
          1.0,
          2.0,
          2.5,
          5.0,
          10.0,
        ].firstWhere((s) => s * power >= rough * 0.999, orElse: () => 10) *
        power,
  );
  if (integer && step != step.roundToDouble()) {
    step = step < 1 ? 1 : 5 * power;
  }
  final from = _clean(min / step).floor(), to = _clean(max / step).ceil();
  return [for (var i = from; i <= to; i++) _clean(i * step)];
}

/// 由最小與最大值算出整齊的刻度，最多 [count] 格。
///
/// [fromZero] 給長條與面積用，用 [wholeTicks] 的規則，最上面的刻度一定不低於
/// 最大值。不從 0 開始的折線，頂部只多留一點空間，圖才不會被壓扁。
/// [integer] 避免金額出現 0.5 元的刻度。
ApTicks niceTicks(
  num min,
  num max, {
  int count = 3,
  bool fromZero = false,
  bool integer = false,
}) {
  if (fromZero) {
    final values = wholeTicks(
      min,
      max,
      count: count,
      zero: true,
      integer: integer,
    );
    return ApTicks(values.first, values.last, values, values[1] - values[0]);
  }
  var low = min.toDouble(), high = max.toDouble();
  if (low == high) {
    final room = low == 0 ? 1.0 : low.abs() * 0.05;
    low -= room;
    high += room;
  }
  final step = niceStep(high - low, count, minStep: integer ? 1 : 0);
  final from = (low / step + 1e-9).floor() * step;
  final to = high <= 0
      ? 0.0
      : math.max(high + (high - from) * 0.06, from + step);
  final values = <double>[];
  for (var i = 0; from + i * step <= to + step * 1e-6; i++) {
    // 避免 0.1 + 0.2 這類小數誤差跑進座標文字
    values.add(double.parse((from + i * step).toStringAsPrecision(12)));
  }
  // 折線不從 0 開始時，底下空一大截就從最低點附近開始，至少留兩條刻度
  final near = low - (high - low) * 0.12;
  if (near > from && values.length > 2) {
    return ApTicks(near, to, values.sublist(1), step);
  }
  return ApTicks(from, math.max(to, from + step * 1e-3), values, step);
}

/// 單調三次曲線：看起來平滑，但兩點之間不會高過或低過真實數字。
///
/// 設計稿的航線與迷你線都用這條，網頁的算法相同。
class ApCurve {
  ApCurve(List<Offset> points) : points = _dedupe(points) {
    final p = this.points;
    if (p.length < 2) return;
    final d = [
      for (var i = 0; i < p.length - 1; i++)
        (p[i + 1].dy - p[i].dy) / (p[i + 1].dx - p[i].dx),
    ];
    _slopes = [
      d.first,
      for (var i = 1; i < d.length; i++)
        d[i - 1] * d[i] <= 0 ? 0.0 : 2 / (1 / d[i - 1] + 1 / d[i]),
      d.last,
    ];
  }

  final List<Offset> points;
  List<double> _slopes = const [];

  static List<Offset> _dedupe(List<Offset> points) {
    final out = <Offset>[];
    for (final p in points) {
      if (out.isNotEmpty && (p.dx - out.last.dx).abs() < 1e-6) {
        out.last = p;
      } else {
        out.add(p);
      }
    }
    return out;
  }

  /// 接到 [path] 後面；沒給就開新的一條。
  Path toPath([Path? path]) {
    final out = path ?? Path();
    if (points.isEmpty) return out;
    out.moveTo(points.first.dx, points.first.dy);
    for (var i = 0; i < points.length - 1; i++) {
      final a = points[i], b = points[i + 1], h = (b.dx - a.dx) / 3;
      out.cubicTo(
        a.dx + h,
        a.dy + _slopes[i] * h,
        b.dx - h,
        b.dy - _slopes[i + 1] * h,
        b.dx,
        b.dy,
      );
    }
    return out;
  }

  /// 曲線在某個 x 的高度，超出範圍就停在頭尾。
  double yAt(double x) {
    if (x <= points.first.dx || points.length == 1) return points.first.dy;
    if (x >= points.last.dx) return points.last.dy;
    var i = 0;
    while (points[i + 1].dx < x) {
      i++;
    }
    final a = points[i], b = points[i + 1], w = b.dx - a.dx;
    final t = (x - a.dx) / w, u = 1 - t;
    return u * u * u * a.dy +
        3 * u * u * t * (a.dy + _slopes[i] * w / 3) +
        3 * u * t * t * (b.dy - _slopes[i + 1] * w / 3) +
        t * t * t * b.dy;
  }
}

/// 把有缺的資料切成一段一段，缺的地方線會斷開。
List<List<Offset>> splitGaps(List<Offset?> points) {
  final out = <List<Offset>>[];
  var open = false;
  for (final p in points) {
    if (p == null) {
      open = false;
    } else if (open) {
      out.last.add(p);
    } else {
      out.add([p]);
      open = true;
    }
  }
  return out;
}

/// 點太多時抽樣，每一小段保留第一點、最低、最高與最後一點，回傳要畫的索引。
List<int> thinIndexes(List<num?> values, {int max = 500}) {
  if (values.length <= max) return List.generate(values.length, (i) => i);
  final size = (values.length / (max / 4)).ceil();
  final keep = <int>{};
  for (var from = 0; from < values.length; from += size) {
    final to = math.min(from + size, values.length);
    keep.addAll([from, to - 1]);
    int? low, high;
    for (var i = from; i < to; i++) {
      final v = values[i];
      if (v == null) {
        keep.add(i);
        continue;
      }
      if (low == null || v < values[low]!) low = i;
      if (high == null || v > values[high]!) high = i;
    }
    if (low != null) keep.addAll([low, high!]);
  }
  return keep.toList()..sort();
}

/// 離 [x] 最近的一點，[positions] 要由小到大。沒有點時是 null。
int? nearestIndex(List<double> positions, double x) {
  if (positions.isEmpty) return null;
  var low = 0, high = positions.length - 1;
  while (low < high) {
    final mid = (low + high) ~/ 2;
    if (positions[mid] < x) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return low > 0 && x - positions[low - 1] <= positions[low] - x
      ? low - 1
      : low;
}

/// 航線的橫軸：第 0 天在最左邊，月底在最右邊。
double dayToX(num day, int daysInMonth, double width) =>
    day / daysInMonth * width;

/// 手指在哪一天。只會落在 1 到 [lastDay]（有資料的最後一天）。
int xToDay(double x, int daysInMonth, double width, int lastDay) =>
    (x / width * daysInMonth).round().clamp(1, math.max(1, lastDay));

/// 每天的花費累加起來。
List<double> cumulative(Iterable<num> daily) {
  var sum = 0.0;
  return [for (final v in daily) sum += v];
}

/// 每天花費的深淺，0 最淡、4 最深；沒有花錢的日子是 null。
///
/// 只拿有花錢的日子排名，所以付房租那天不會讓其他日子全部變白。
/// 金額相同的日子一定同一級；金額有高有低時，最高的那天一定最深。和網頁
/// `lib/chartScale.ts` 的 `rankLevels` 相同。
List<int?> heatLevels(List<num?> daily) {
  final spent = [
    for (final v in daily)
      if (v != null && v > 0) v,
  ]..sort();
  // 一整年有三百多天，先記好每個金額第一次與最後一次排在哪裡。
  final first = <num, int>{}, last = <num, int>{};
  for (final (i, v) in spent.indexed) {
    first[v] ??= i;
    last[v] = i;
  }
  int level(num v) {
    if (v == spent.last && spent.first != v) return 4;
    final rank = (first[v]! + last[v]! + 1) / 2;
    return math.max(0, (rank / spent.length * 5).ceil() - 1);
  }

  return [for (final v in daily) v == null || v <= 0 ? null : level(v)];
}

/// 時間軸上的一個標記。
typedef ApDateTick = ({DateTime date, String label});

/// 挑整齊的日期當刻度：同一年標「3月」，每年 1 月標年份；一個多月內標「12/8」。
List<ApDateTick> dateTicks(DateTime from, DateTime to, int maxCount) {
  final days = to.difference(from).inDays;
  final limit = math.max(1, maxCount);
  if (days <= 0) return [(date: from, label: '${from.month}/${from.day}')];
  if (days <= 45) {
    final step = [
      1,
      2,
      7,
      14,
      28,
    ].firstWhere((s) => days / s + 1 <= limit, orElse: () => days);
    // 從最後一天往回數，最後一天通常是今天，最想知道的是它
    final out = <ApDateTick>[];
    for (var back = 0; back <= days; back += step) {
      final d = DateTime(to.year, to.month, to.day - back);
      if (d.isBefore(DateTime(from.year, from.month, from.day))) break;
      out.insert(0, (date: d, label: '${d.month}/${d.day}'));
    }
    return out;
  }
  final months = (to.year - from.year) * 12 + to.month - from.month;
  final step = [
    1,
    2,
    3,
    6,
    12,
    24,
    60,
    120,
  ].firstWhere((s) => months / s <= limit, orElse: () => 240);
  final many = months > 12;
  final out = <ApDateTick>[];
  for (var m = from.year * 12 + from.month - 1; ; m++) {
    final d = DateTime(m ~/ 12, m % 12 + 1);
    if (d.isAfter(to)) break;
    final hit = step < 12
        ? d.month % step == 0 || step == 1
        : d.month == 1 && d.year % (step ~/ 12) == 0;
    // 每季用 3、6、9、12 月，跨年時改用 1、4、7、10 月才標得到年份
    final quarter = many && step < 12 ? (d.month - 1) % step == 0 : hit;
    if (quarter && !d.isBefore(from)) {
      out.add((
        date: d,
        label: many && d.month == 1 ? '${d.year}' : '${d.month}月',
      ));
    }
  }
  return out;
}
