// 迷你線：清單或卡片裡看個方向，沒有座標也不能拖曳。
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'chart_scale.dart';
import 'chart_scrub.dart';
import 'chart_theme.dart';

class ApSpark extends StatelessWidget {
  const ApSpark({
    super.key,
    required this.values,
    this.height = 32,
    this.width,
    this.color,
    this.semanticsLabel,
  });

  /// 由舊到新，null 是缺資料，線會斷開。
  final List<num?> values;
  final double height;

  /// 沒給就撐滿。
  final double? width;

  /// 預設次文字色。
  final Color? color;

  /// 報讀文字。旁邊已經有數字時不用給，報讀軟體會跳過這條線。
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final palette = ApChartTheme.of(context);
    return Semantics(
      label: semanticsLabel,
      image: semanticsLabel != null,
      child: RepaintBoundary(
        child: ApReveal(
          builder: (context, progress) => SizedBox(
            height: height,
            width: width ?? double.infinity,
            child: CustomPaint(
              painter: ApSparkPainter(
                values: values,
                line: color ?? palette.text2,
                dot: color ?? palette.text,
                ring: palette.surface,
                progress: progress,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ApSparkPainter extends CustomPainter {
  const ApSparkPainter({
    required this.values,
    required this.line,
    required this.dot,
    required this.ring,
    required this.progress,
  });

  final List<num?> values;
  final Color line, dot, ring;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final all = values.nonNulls;
    if (all.isEmpty) return;
    final low = all.reduce(math.min), high = all.reduce(math.max);
    // 上下各留 6，最後一點的外圈才不會被切掉
    final y = low == high
        ? ApScale(low - 1, high + 1, size.height - 6, 6)
        : ApScale(low.toDouble(), high.toDouble(), size.height - 6, 6);
    double x(int i) => values.length == 1
        ? size.width / 2
        : 2 + i / (values.length - 1) * (size.width - 8);
    final points = [
      for (final (i, v) in values.indexed)
        v == null ? null : Offset(x(i), y(v)),
    ];
    canvas
      ..save()
      ..clipRect(Rect.fromLTWH(0, 0, size.width * progress, size.height));
    for (final part in splitGaps(points)) {
      if (part.length == 1) {
        canvas.drawCircle(part.single, 1.5, Paint()..color = line);
      } else {
        canvas.drawPath(
          ApCurve(part).toPath(),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..color = line,
        );
      }
    }
    final end = points.lastWhere((p) => p != null)!;
    canvas
      ..drawCircle(end, 6, Paint()..color = ring)
      ..drawCircle(end, 4, Paint()..color = dot)
      ..restore();
  }

  @override
  bool shouldRepaint(ApSparkPainter old) => true;
}
