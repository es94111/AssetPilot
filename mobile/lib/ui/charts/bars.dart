// 長條圖：月收支並排、股利的已領與預估。
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../generated/design_tokens.dart';
import '../../l10n.dart';
import 'chart_frame.dart';
import 'chart_parts.dart';
import 'chart_labels.dart';
import '../money_format.dart';
import 'chart_scale.dart';
import 'chart_theme.dart';
import 'line.dart' show ApLegend, ApLegendStyle;

/// 一組數字，例如「收入」「支出」或「已領」「預估」。
@immutable
class ApBarSeries {
  const ApBarSeries({
    required this.name,
    required this.values,
    this.color,
    this.hatched = false,
  });

  final String name;

  /// 和 `ApBars.labels` 一樣長。null 是沒有資料，0 不畫高度。
  final List<num?> values;

  /// 預設第一組是收入色、第二組是收支圖的支出色。
  final Color? color;

  /// 斜線，表示還沒發生、只是預估。
  final bool hatched;
}

/// 長條圖，縱軸一定從 0 開始。
class ApBars extends StatelessWidget {
  const ApBars({
    super.key,
    required this.labels,
    required this.series,
    this.titles,
    this.stacked = false,
    this.style = const ApNumberStyle.money(),
    this.heading,
    this.summary,
    this.semanticsSummary,
    this.height = 220,
    this.hidden = false,
    this.showTable = true,
    this.highlight,
    this.extra,
    this.onOpen,
    this.state = const ApChartState.ready(),
    this.emptyText,
    this.emptyAction,
  }) : assert(series.length > 0 && series.length <= 3);

  /// 每根下面的短文字，例如「8月」。寬度不夠時會隔幾個寫一個。
  final List<String> labels;

  /// 讀數與報讀用的完整標題，例如「2026 年 8 月」，沒給就用 [labels]。
  final List<String>? titles;

  final List<ApBarSeries> series;

  /// true 疊成一根（股利：已領＋預估），false 並排（收入、支出）。
  final bool stacked;

  final ApNumberStyle style;

  /// 標題，和「看表格」同一列；外面已經有標題就不用給。
  final String? heading;

  /// 圖上方的一句結論。
  final String? summary;
  final String? semanticsSummary;
  final double height;
  final bool hidden, showTable;

  /// 這一根的文字加深，通常是本月。
  final int? highlight;

  /// 從同一根算出來的另一個數字，例如結餘。只寫在讀數與表格，不畫出來。
  final ({String name, num? Function(int index) of})? extra;

  /// 打開第幾根的明細。第一下看讀數，再點一次才打開。
  final ValueChanged<int>? onOpen;

  final ApChartState state;
  final String? emptyText;
  final Widget? emptyAction;

  String _full(num? v) => v == null
      ? trKey('uiAppChartMissing')
      : hidden
      ? hiddenAmount
      : style.full(v);

  String _title(int i) => titles?[i] ?? labels[i];

  List<Color> _colors(ApPalette p) => [
    for (final (i, s) in series.indexed)
      s.color ??
          (stacked || i == 0
              ? p.income
              : i == 1
              ? p.expenseChart
              : p.text2),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = ApChartTheme.of(context);
    assert(series.every((s) => s.values.length == labels.length));
    final colors = _colors(palette);
    ApBarLayout layout(Size size) => ApBarLayout(
      size: size,
      labels: labels,
      values: [for (final s in series) s.values],
      stacked: stacked,
      style: style,
      hidden: hidden,
      axisText: chartText(context, ApType.tiny, palette.text3),
      scaler: MediaQuery.textScalerOf(context),
    );

    return ApChartFrame(
      state: state,
      height: height + (chartTextScale(context) - 1) * 40,
      count: labels.length,
      // 全部是 0 就是「這段期間沒有資料」，不畫一排空的軸
      hasData: series.any((s) => s.values.any((v) => v != null && v != 0)),
      heading: heading,
      summary: summary,
      hidden: hidden,
      emptyText: emptyText,
      emptyAction: emptyAction,
      initial: highlight,
      onActivate: onOpen,
      semanticsLabel: semanticsSummary ?? _describeAll(),
      title: _title,
      readings: (i) => [
        for (final (n, s) in series.indexed)
          (color: colors[n], name: s.name, value: _full(s.values[i])),
        if (extra case final extra?)
          (color: null, name: extra.name, value: _full(extra.of(i))),
      ],
      legend: series.length < 2
          ? null
          : (index) => ApLegend(
              items: [
                for (final (n, s) in series.indexed)
                  (
                    color: colors[n],
                    label: s.name,
                    value: index == null ? null : _full(s.values[index]),
                    style: s.hatched
                        ? ApLegendStyle.hatched
                        : ApLegendStyle.box,
                  ),
              ],
            ),
      table: !showTable
          ? null
          : ApChartTable(
              columns: [
                trKey('uiAppChartMonth'),
                for (final s in series) s.name,
                ?extra?.name,
              ],
              rows: [
                for (var i = labels.length - 1; i >= 0; i--)
                  [
                    _title(i),
                    for (final s in series) _full(s.values[i]),
                    if (extra case final extra?) _full(extra.of(i)),
                  ],
              ],
            ),
      indexAt: (p, size) => layout(size).indexAt(p.dx),
      plot: (context, selected, progress) => LayoutBuilder(
        builder: (context, box) => CustomPaint(
          painter: ApBarPainter(
            layout: layout(box.biggest),
            colors: colors,
            hatched: [for (final s in series) s.hatched],
            palette: palette,
            selected: selected,
            highlight: highlight,
            progress: progress,
          ),
        ),
      ),
    );
  }

  String _describeAll() {
    if (hidden) {
      return '${[for (final s in series) s.name].join('、')}，${trKey('uiAppChartHiddenNote')}';
    }
    return [
      ?summary,
      for (final s in series)
        if (s.values.nonNulls.isNotEmpty)
          () {
            var best = -1;
            for (final (i, v) in s.values.indexed) {
              if (v != null && (best < 0 || v > s.values[best]!)) best = i;
            }
            return trKey('uiAppChartBarSummary', {
              'name': s.name,
              'high': '${_title(best)} ${_full(s.values[best])}',
            });
          }(),
    ].join('，');
  }
}

/// 長條的位置計算。
class ApBarLayout {
  ApBarLayout({
    required this.size,
    required this.labels,
    required this.values,
    required this.stacked,
    required this.style,
    required this.hidden,
    required this.axisText,
    required this.scaler,
  }) {
    var low = 0.0, high = 0.0;
    for (var i = 0; i < labels.length; i++) {
      var up = 0.0, down = 0.0;
      for (final s in values) {
        final v = (s[i] ?? 0).toDouble();
        if (stacked) {
          v > 0 ? up += v : down += v;
        } else {
          up = math.max(up, v);
          down = math.min(down, v);
        }
      }
      high = math.max(high, up);
      low = math.min(low, down);
    }
    ticks = niceTicks(
      low,
      high,
      count: size.height < 180 ? 2 : 4,
      fromZero: true,
      integer: style.whole,
    );
    tickLabels = [
      if (!hidden)
        for (final text in style.axisLabels(ticks.values))
          chartLabel(text, axisText, scaler),
    ];
    final left = tickLabels.isEmpty
        ? 0.0
        : tickLabels.map((t) => t.width).reduce(math.max) + 12;
    final line = chartLabel('0', axisText, scaler).height;
    plot = Rect.fromLTRB(left, 8, size.width, size.height - line - 8);
    y = ApScale(ticks.from, ticks.to, plot.bottom, plot.top);
    column = plot.width / labels.length;
  }

  final Size size;
  final List<String> labels;
  final List<List<num?>> values;
  final bool stacked, hidden;
  final ApNumberStyle style;
  final TextStyle axisText;
  final TextScaler scaler;
  late final ApTicks ticks;
  late final List<TextPainter> tickLabels;
  late final Rect plot;
  late final ApScale y;

  /// 每一組佔的寬度，整欄都可以點。
  late final double column;

  int? indexAt(double x) => labels.isEmpty
      ? null
      : ((x - plot.left) / column).floor().clamp(0, labels.length - 1);

  double center(int i) => plot.left + column * (i + 0.5);

  /// 第 [i] 組每一根的範圍；沒有資料或是 0 就沒有。
  List<Rect?> rects(int i) {
    final lanes = stacked ? 1 : values.length;
    final width = math.min(
      28.0,
      math.max(3.0, (column * 0.68 - 2 * (lanes - 1)) / lanes),
    );
    final total = width * lanes + 2 * (lanes - 1);
    var up = 0.0, down = 0.0;
    return [
      for (final (n, s) in values.indexed)
        () {
          final v = (s[i] ?? 0).toDouble();
          if (v == 0) return null;
          final x = center(i) - total / 2 + (stacked ? 0 : n * (width + 2));
          final base = stacked ? (v > 0 ? up : down) : 0.0;
          if (stacked) v > 0 ? up += v : down += v;
          // 有錢但很小時，至少看得到一條線
          final a = y(base);
          var b = y(base + v);
          if ((a - b).abs() < 1.5) b = a - 1.5 * v.sign;
          return Rect.fromLTRB(x, math.min(a, b), x + width, math.max(a, b));
        }(),
    ];
  }
}

class ApBarPainter extends CustomPainter {
  const ApBarPainter({
    required this.layout,
    required this.colors,
    required this.hatched,
    required this.palette,
    required this.selected,
    required this.highlight,
    required this.progress,
  });

  final ApBarLayout layout;
  final List<Color> colors;
  final List<bool> hatched;
  final ApPalette palette;
  final int? selected, highlight;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final l = layout, plot = l.plot, zero = l.y(0);
    if (selected != null) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          l.plot.left + l.column * selected!,
          0,
          l.plot.left + l.column * (selected! + 1),
          size.height,
          const Radius.circular(ApCorner.tag),
        ),
        Paint()..color = palette.surface2,
      );
    }
    for (final (i, v) in l.ticks.values.indexed) {
      final y = l.y(v).floorToDouble() + 0.5;
      canvas.drawLine(
        Offset(plot.left, y),
        Offset(plot.right, y),
        Paint()
          ..strokeWidth = 1
          ..color = v == 0 ? palette.lineStrong : palette.line,
      );
      if (i < l.tickLabels.length) {
        final t = l.tickLabels[i];
        t.paint(canvas, Offset(plot.left - 12 - t.width, y - t.height / 2));
      }
    }

    for (var i = 0; i < l.labels.length; i++) {
      final rects = l.rects(i);
      for (final (n, full) in rects.indexed) {
        if (full == null) continue;
        final up = full.top < zero - 0.01;
        final rect = Rect.fromLTRB(
          full.left,
          zero + (full.top - zero) * progress,
          full.right,
          zero + (full.bottom - zero) * progress,
        );
        // 疊起來時只有最外面那段有圓角
        final outer =
            !l.stacked ||
            !rects.any(
              (r) =>
                  r != null && (up ? r.top < full.top : r.bottom > full.bottom),
            );
        final r = Radius.circular(outer ? math.min(4, rect.width / 2) : 0);
        final shape = RRect.fromRectAndCorners(
          rect,
          topLeft: up ? r : Radius.zero,
          topRight: up ? r : Radius.zero,
          bottomLeft: up ? Radius.zero : r,
          bottomRight: up ? Radius.zero : r,
        );
        final fill = Paint()..color = colors[n];
        if (hatched[n]) {
          paintHatch(canvas, shape, colors[n], width: 1.75, every: 5);
          canvas.drawRRect(
            shape.deflate(0.75),
            fill
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5,
          );
        } else {
          canvas.drawRRect(shape, fill);
        }
      }
    }
    _labels(canvas, size);
  }

  void _labels(Canvas canvas, Size size) {
    final l = layout;
    TextPainter text(int i) => chartLabel(
      l.labels[i],
      i == highlight || i == selected
          ? l.axisText.copyWith(
              color: palette.text,
              fontWeight: FontWeight.w600,
            )
          : l.axisText,
      l.scaler,
    );
    final widest = [for (var i = 0; i < l.labels.length; i++) text(i).width]
        .fold(0.0, math.max);
    final every = math.max(1, ((widest + 10) / l.column).ceil());
    // 從最後一根往回數，最新的一定有字
    var right = double.infinity;
    for (var i = l.labels.length - 1; i >= 0; i -= every) {
      final p = text(i);
      final x = (l.center(i) - p.width / 2).clamp(
        0.0,
        math.max(0.0, size.width - p.width),
      );
      if (x + p.width + 6 > right) continue;
      right = x.toDouble();
      p.paint(canvas, Offset(x.toDouble(), size.height - p.height));
    }
  }

  @override
  bool shouldRepaint(ApBarPainter old) => true;
}
