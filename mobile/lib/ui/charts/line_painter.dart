// 折線圖的座標計算與繪製。
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../generated/design_tokens.dart';
import 'chart_labels.dart';
import 'chart_scale.dart';
import 'chart_theme.dart';
import 'line.dart';

class ApLineLayout {
  ApLineLayout({
    required this.size,
    required this.dates,
    required this.series,
    required this.colors,
    required this.style,
    required this.monthly,
    required this.rule,
    required this.marks,
    required this.fromZero,
    required this.hidden,
    required this.endLabels,
    required this.axisText,
    required this.strongText,
    required this.scaler,
  }) {
    _measure();
  }

  final Size size;
  final List<DateTime> dates;
  final List<ApLineSeries> series;
  final List<Color> colors;
  final ApNumberStyle style;
  final bool monthly, fromZero, hidden, endLabels;
  final ApLineRule? rule;
  final List<ApLineMark> marks;
  final TextStyle axisText, strongText;
  final TextScaler scaler;

  late final ApTicks ticks;
  late final ApScale y;

  /// 每個日期的 x。
  late final List<double> xs;

  /// 每條線的點，缺資料是 null。
  late final List<List<Offset?>> points;

  /// 繪圖範圍，不含座標文字。
  late final Rect plot;
  final List<(TextPainter, Offset)> axis = [];
  final List<ApPlacedLabel> labels = [];
  final List<(ApLineMark, Offset)> markers = [];

  int? indexAt(double x) => nearestIndex(xs, x);

  void _measure() {
    final values = [
      for (final s in series) ...s.values.nonNulls,
      if (rule != null) rule!.value,
      for (final m in marks) ?m.value,
    ];
    ticks = niceTicks(
      values.reduce(math.min),
      values.reduce(math.max),
      // 從 0 開始的面積圖和網頁一樣密。
      count: fromZero
          ? (size.height < 180 ? 2 : 4)
          : size.height < 160
          ? 2
          : 3,
      fromZero: fromZero,
      integer: fromZero && style.whole,
    );

    final tickLabels = [
      if (!hidden)
        for (final text in style.axisLabels(ticks.values))
          chartLabel(text, axisText, scaler),
    ];
    final left = tickLabels.isEmpty
        ? 0.0
        : tickLabels.map((t) => t.width).reduce(math.max) + 12;
    final names = [
      if (endLabels)
        for (final s in series)
          chartLabel(
            s.name,
            axisText.copyWith(
              color: s.compare ? axisText.color : strongText.color,
              fontWeight: FontWeight.w600,
            ),
            scaler,
          ),
    ];
    final right = names.isEmpty
        ? 8.0
        : names.map((t) => t.width).reduce(math.max) + 16;
    final line = chartLabel('0', axisText, scaler).height;
    plot = Rect.fromLTRB(left, 8, size.width - right, size.height - line - 10);
    y = ApScale(ticks.from, ticks.to, plot.bottom, plot.top);

    final first = dates.first;
    final span = dates.last.difference(first).inHours;
    xs = [
      for (final (i, d) in dates.indexed)
        plot.left +
            (span > 0
                    ? d.difference(first).inHours / span
                    : dates.length == 1
                    ? 0.5
                    : i / (dates.length - 1)) *
                plot.width,
    ];
    points = [
      for (final s in series)
        [
          for (final (i, v) in s.values.indexed)
            v == null ? null : Offset(xs[i], y(v)),
        ],
    ];

    for (final (i, label) in tickLabels.indexed) {
      axis.add((
        label,
        Offset(left - 12 - label.width, y(ticks.values[i]) - label.height / 2),
      ));
    }
    _dateLabels(first);
    if (names.isNotEmpty) _endNames(names);
    _annotate();
  }

  void _dateLabels(DateTime first) {
    final widest = chartLabel('12月', axisText, scaler).width;
    final room = (plot.width / (widest * 2.1)).floor().clamp(2, 6);
    final List<(double, String)> marks;
    if (monthly) {
      final step = math.max(1, (dates.length / room).ceil());
      final many = dates.length > 13;
      marks = [
        for (var i = dates.length - 1; i >= 0; i -= step)
          (
            xs[i],
            many && dates[i].month == 1
                ? '${dates[i].year}'
                : '${dates[i].month}月',
          ),
      ];
    } else {
      final span = dates.last.difference(first).inHours;
      marks = [
        for (final t in dateTicks(first, dates.last, room))
          (
            plot.left +
                (span == 0 ? 0.5 : t.date.difference(first).inHours / span) *
                    plot.width,
            t.label,
          ),
      ];
    }
    final taken = <Rect>[];
    for (final (x, text) in marks) {
      final p = chartLabel(text, axisText, scaler);
      final at = Offset(
        (x - p.width / 2).clamp(plot.left, size.width - p.width),
        size.height - p.height,
      );
      final rect = (at & p.size).inflate(4);
      if (taken.any(rect.overlaps)) continue;
      taken.add(rect);
      axis.add((p, at));
    }
  }

  // 線尾的名稱：靠太近時往下推開
  void _endNames(List<TextPainter> names) {
    final ends = [
      for (final (i, p) in points.indexed)
        (i, p.lastWhere((o) => o != null, orElse: () => null)?.dy ?? 0),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    var floor = -double.infinity;
    for (final (i, dy) in ends) {
      final p = names[i];
      final top = math.max(dy - p.height / 2, floor);
      axis.add((p, Offset(plot.right + 14, top)));
      floor = top + p.height;
    }
  }

  void _annotate() {
    final main = points.first;
    final solid = [
      for (final s in points)
        for (final part in splitGaps(s))
          if (part.length > 1) ...samplePath(Path()..addPolygon(part, false)),
    ];
    final requests = <ApLabelRequest>[];
    if (rule case final r?) {
      final p = chartLabel(
        hidden ? '${r.label} •••••' : '${r.label} ${style.full(r.value)}',
        strongText,
        scaler,
      );
      final at = y(r.value);
      final right = plot.right - p.width, mid = plot.center.dx - p.width / 2;
      requests.add(
        ApLabelRequest(
          'rule',
          p,
          [
            for (final dy in [at + 5, at - p.height - 4]) ...[
              Offset(right, dy),
              Offset(mid, dy),
              Offset(plot.left + 4, dy),
            ],
          ],
          ignore: const {'line'},
        ),
      );
    }
    for (final (n, m) in marks.indexed) {
      if (m.index < 0 || m.index >= dates.length) continue;
      final base = m.value == null ? main[m.index]?.dy : y(m.value!);
      if (base == null) continue;
      final at = Offset(xs[m.index], base);
      markers.add((m, at));
      final p = chartLabel(m.label(hidden), strongText, scaler);
      final x = (at.dx - p.width / 2)
          .clamp(plot.left, plot.right - p.width)
          .toDouble();
      final below = Offset(x, at.dy + 9);
      final above = Offset(x, at.dy - p.height - 11);
      requests.add(
        ApLabelRequest(
          'mark$n',
          p,
          [
            if (m.kind == ApLineMarkKind.sell) ...[
              above,
              below,
            ] else ...[
              below,
              above,
            ],
            Offset(at.dx - p.width - 4, at.dy - p.height - 8),
            Offset(at.dx + 9, at.dy + 5),
            Offset(at.dx + 9, at.dy - p.height - 8),
            Offset(at.dx - p.width - 9, at.dy + 5),
            Offset(at.dx + 11, at.dy - p.height / 2),
            Offset(at.dx + 14, at.dy - p.height * 0.8),
            Offset(at.dx - 11 - p.width, at.dy - p.height / 2),
          ],
          ignore: const {'line', 'rule'},
        ),
      );
    }
    labels.addAll(
      placeLabels(
        requests,
        bounds: Rect.fromLTRB(plot.left, 0, plot.right + 1, plot.bottom + 2),
        lines: {
          'line': solid,
          if (rule != null)
            'rule': [
              for (var x = plot.left; x <= plot.right; x += 4)
                Offset(x, y(rule!.value)),
            ],
        },
        blocks: [
          for (final (_, at) in markers)
            Rect.fromCenter(center: at, width: 15, height: 14),
        ],
      ),
    );
  }
}

class ApLinePainter extends CustomPainter {
  const ApLinePainter({
    required this.layout,
    required this.palette,
    required this.selected,
    required this.progress,
  });

  final ApLineLayout layout;
  final ApPalette palette;
  final int? selected;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final l = layout, plot = l.plot;
    final grid = Paint()
      ..color = palette.line
      ..strokeWidth = 1;
    for (final v in l.ticks.values) {
      final y = l.y(v).floorToDouble() + 0.5;
      // 有正有負時，0 的線深一階
      final zero = v == 0 && l.ticks.from < 0;
      canvas.drawLine(
        Offset(plot.left, y),
        Offset(plot.right + 8, y),
        zero
            ? (Paint()
                ..strokeWidth = 1
                ..color = palette.lineStrong)
            : grid,
      );
    }
    for (final (painter, at) in l.axis) {
      painter.paint(canvas, at);
    }

    canvas
      ..save()
      ..clipRect(
        Rect.fromLTRB(
          0,
          -20,
          progress >= 1 ? size.width : plot.left + plot.width * progress,
          size.height,
        ),
      );
    _shade(canvas);
    if (l.rule case final rule?) {
      final y = l.y(rule.value);
      canvas.drawPath(
        dashPath(
          Path()
            ..moveTo(plot.left, y)
            ..lineTo(plot.right + 8, y),
          5,
          4,
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = palette.text2,
      );
    }
    // 主角最後畫，疊在比較線上面
    for (var i = l.series.length - 1; i >= 0; i--) {
      _line(canvas, i);
    }
    for (final (mark, at) in l.markers) {
      _marker(canvas, mark.kind, at);
    }
    canvas.restore();

    if (selected != null) _cursor(canvas, selected!);
    for (final label in l.labels) {
      paintHaloLabel(canvas, label, palette.surface);
    }
  }

  void _line(Canvas canvas, int i) {
    final series = layout.series[i], points = layout.points[i];
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = series.compare ? 1.5 : 2.25
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = layout.colors[i];
    final kept = [for (final k in thinIndexes(series.values)) points[k]];
    for (final part in splitGaps(kept)) {
      if (part.length == 1) {
        // 前後都缺資料的單獨一點，畫小圓點才看得到
        canvas.drawCircle(part.single, 2.5, Paint()..color = layout.colors[i]);
        continue;
      }
      final path = Path()..addPolygon(part, false);
      canvas.drawPath(series.compare ? dashPath(path, 4, 4) : path, paint);
    }
    if (!series.compare) {
      final end = points.lastWhere((p) => p != null, orElse: () => null);
      if (end != null) _dot(canvas, end, 4, layout.colors[i]);
    }
  }

  void _dot(Canvas canvas, Offset at, double r, Color color) => canvas
    ..drawCircle(at, r + 2, Paint()..color = palette.surface)
    ..drawCircle(at, r, Paint()..color = color);

  void _shade(Canvas canvas) {
    if (layout.series.length != 1) return;
    final plot = layout.plot, rule = layout.rule;
    final parts = splitGaps(layout.points.first).where((p) => p.length > 1);
    Path under(List<Offset> part, double base) => Path()
      ..addPolygon([
        ...part,
        Offset(part.last.dx, base),
        Offset(part.first.dx, base),
      ], true);
    if (rule != null && rule.shade) {
      final base = layout.y(rule.value);
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(plot.left, 0, plot.right, base));
      for (final p in parts) {
        canvas.drawPath(under(p, base), Paint()..color = palette.upSoft);
      }
      canvas.restore();
    } else if (layout.fromZero && layout.ticks.from >= 0) {
      final color = layout.colors.first;
      final top = palette.bg.computeLuminance() < 0.2 ? 0.22 : 0.16;
      for (final p in parts) {
        canvas.drawPath(
          under(p, plot.bottom),
          Paint()
            ..shader = ui.Gradient.linear(plot.topCenter, plot.bottomCenter, [
              color.withValues(alpha: top),
              color.withValues(alpha: 0),
            ]),
        );
      }
    }
  }

  void _marker(Canvas canvas, ApLineMarkKind kind, Offset at) {
    final Path shape;
    final Color color;
    switch (kind) {
      case ApLineMarkKind.buy:
        shape = Path()
          ..addPolygon([
            at + const Offset(0, -7),
            at + const Offset(7.5, 6),
            at + const Offset(-7.5, 6),
          ], true);
        color = palette.accent;
      case ApLineMarkKind.sell:
        shape = Path()
          ..addPolygon([
            at + const Offset(0, 7),
            at + const Offset(7.5, -6),
            at + const Offset(-7.5, -6),
          ], true);
        color = palette.text2;
      case ApLineMarkKind.dividend:
        shape = Path()
          ..addPolygon([
            at + const Offset(0, -6),
            at + const Offset(6, 0),
            at + const Offset(0, 6),
            at + const Offset(-6, 0),
          ], true);
        color = palette.income;
    }
    canvas
      ..drawPath(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeJoin = StrokeJoin.round
          ..color = palette.surface,
      )
      ..drawPath(shape, Paint()..color = color);
  }

  void _cursor(Canvas canvas, int i) {
    final x = layout.xs[i], plot = layout.plot;
    canvas.drawLine(
      Offset(x, 0),
      Offset(x, plot.bottom),
      Paint()
        ..color = palette.text3
        ..strokeWidth = 1,
    );
    for (var s = layout.series.length - 1; s >= 0; s--) {
      if (layout.points[s][i] case final at?) {
        _dot(canvas, at, 5, layout.colors[s]);
      }
    }
  }

  @override
  bool shouldRepaint(ApLinePainter old) =>
      old.layout != layout ||
      old.selected != selected ||
      old.progress != progress ||
      old.palette != palette;
}
