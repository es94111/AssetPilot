// 航線的繪製，位置都由 route_scene.dart 算好。
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../generated/design_tokens.dart';
import 'chart_labels.dart';
import 'plane.dart';
import 'route_scene.dart';

class ApRoutePainter extends CustomPainter {
  const ApRoutePainter({
    required this.scene,
    required this.sky,
    required this.progress,
    required this.selected,
    required this.lineWidth,
    required this.planeLine,
  });

  final ApRouteScene scene;
  final ApSky sky;
  final double progress, lineWidth;

  /// 選到第幾天（從 1 開始）。
  final int? selected;
  final Color planeLine;

  static const barHeight = 10.0;

  @override
  void paint(Canvas canvas, Size size) {
    final g = scene.geometry, w = g.width, h = g.height;
    canvas
      ..save()
      ..translate(0, scene.origin);

    // 整齊的橫線，寬的畫面才有
    final faint = Paint()
      ..color = sky.route.withValues(alpha: 0.12)
      ..strokeWidth = 1;
    for (final v in scene.texts.axis.keys) {
      final y = g.y(v).roundToDouble() + 0.5;
      canvas.drawLine(Offset(0, y), Offset(w, y), faint);
    }

    final head = g.plane?.dx ?? w;
    final reach = head * progress;

    // 上個月
    if (scene.previousPath != null) {
      canvas.drawPath(
        scene.previousPath!,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = sky.routeSoft.withValues(alpha: progress),
      );
    }

    // 預算水平線
    final budgetY = g.budgetY;
    final tooMuch = g.data.over || (g.data.left ?? 0) < 0;
    if (budgetY != null) {
      canvas.drawPath(
        dashPath(
          Path()
            ..moveTo(0, budgetY)
            ..lineTo(w, budgetY),
          2,
          4,
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = tooMuch ? scene.warn : sky.routeSoft,
      );
    }

    // 本月：預算線以上換成琥珀色
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = lineWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = sky.route;
    void flown(double top, double bottom, Color color) {
      canvas
        ..save()
        ..clipRect(
          Rect.fromLTRB(-8, top, reach + (progress < 1 ? 0 : 4), bottom),
        )
        ..drawPath(scene.flownPath, line..color = color)
        ..restore();
    }

    if (g.data.over) {
      flown(budgetY!, h + 4, sky.route);
      flown(-20, budgetY, scene.warn);
    } else {
      flown(-20, h + 4, sky.route);
    }

    // 到月底的點線
    final dot = Paint()
      ..color = (tooMuch ? scene.warn : sky.route).withValues(alpha: progress);
    for (final p in scene.planDots) {
      if (g.target != null && (p - g.target!).distance < 8) continue;
      canvas.drawCircle(p, lineWidth / 2, dot);
    }
    if (g.target case final target?) {
      _ring(canvas, target, 5, sky.route, 2.5);
    } else if (g.plan != null) {
      _ring(canvas, g.plan!.points.last, 4, scene.warn, 2.5);
    }

    _bar(canvas, w, h);

    // 過去的月份：線的終點
    if (g.plane == null) {
      final end = g.flown.points.last;
      _ring(canvas, end, 5, g.data.over ? scene.warn : sky.route, 2.5);
    }

    // 選到的那一天
    final day = selected;
    if (day != null) {
      final x = g.x(day), at = Offset(x, g.flown.yAt(x));
      canvas.drawLine(
        at,
        Offset(x, h),
        Paint()
          ..color = sky.route.withValues(alpha: 0.55)
          ..strokeWidth = 1.5,
      );
      if (g.previous != null) {
        canvas.drawCircle(
          Offset(x, g.previous!.yAt(x)),
          3.5,
          Paint()..color = sky.routeSoft,
        );
      }
      canvas
        ..drawCircle(at, 7, Paint()..color = ApSky.planeBody)
        ..drawCircle(at, 5, Paint()..color = sky.route);
    }

    // 飛機與今天的直線
    final plane = g.plane;
    if (plane != null) {
      final x = reach;
      final y = progress >= 1
          ? plane.dy
          : math.min(g.flown.yAt(x), h - g.runway);
      _todayLine(canvas, plane.dx, y + scene.planeSize * 0.5, h);
      paintPlane(
        canvas,
        Offset(x, y),
        g.tilt * progress,
        scene.planeSize,
        planeLine,
      );
    }

    for (final label in scene.labels) {
      final hide =
          day != null &&
          (label.id.startsWith('today') ||
              (label.id != 'previous' && label.offset.dy < 0));
      if (hide) continue;
      if (label.id == 'over') {
        final r = label.rect;
        canvas.drawRRect(
          RRect.fromLTRBR(
            r.left,
            r.top - 1,
            r.right,
            r.bottom + 1,
            Radius.circular(r.height / 2 + 1),
          ),
          Paint()..color = scene.warn,
        );
      }
      label.painter.paint(canvas, label.offset);
    }
    canvas.restore();
  }

  void _ring(Canvas canvas, Offset at, double r, Color color, double width) {
    canvas
      ..drawCircle(at, r, Paint()..color = ApSky.planeBody)
      ..drawCircle(
        at,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = color,
      );
  }

  // 今天的直線一路接到長條下緣外 4，穿過已花的部分時改用亮色才看得到
  void _todayLine(Canvas canvas, double x, double from, double h) {
    final paint = Paint()
      ..strokeWidth = 1.5
      ..color = sky.route;
    if (from < h) canvas.drawLine(Offset(x, from), Offset(x, h), paint);
    canvas.drawLine(
      Offset(x, h + barHeight),
      Offset(x, h + barHeight + 4),
      paint,
    );
    final filled = _filledTo(scene.geometry.width);
    canvas.drawLine(
      Offset(x, h),
      Offset(x, h + barHeight),
      paint..color = x < filled - 6 ? sky.colors[2] : sky.route,
    );
  }

  double _filledTo(double w) {
    final d = scene.geometry.data;
    if (d.limit == null) return 0;
    return w * d.spent / math.max(d.limit!, d.spent + d.kept) * progress;
  }

  // 預算長條：已花、先留的固定支出（斜線）、超出的部分（琥珀色加斜線）
  void _bar(Canvas canvas, double w, double h) {
    final d = scene.geometry.data;
    final all = RRect.fromLTRBR(
      0,
      h,
      w,
      h + barHeight,
      const Radius.circular(barHeight / 2),
    );
    if (d.limit == null) {
      // 沒有預算就沒有比例可看，只留一條地平線
      canvas.drawLine(
        Offset(0, h + barHeight / 2),
        Offset(w, h + barHeight / 2),
        Paint()
          ..color = sky.route.withValues(alpha: 0.3)
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
      return;
    }
    canvas
      ..save()
      ..clipRRect(all)
      ..drawRRect(all, Paint()..color = sky.route.withValues(alpha: 0.14));
    final whole = math.max(d.limit!, d.spent + d.kept);
    double at(double v) => w * v / whole * progress;
    final within = math.min(d.spent, d.limit!);
    final top = h, bottom = h + barHeight;
    canvas.drawRect(
      Rect.fromLTRB(0, top, at(within), bottom),
      Paint()..color = sky.route,
    );
    if (d.over) {
      final excess = Rect.fromLTRB(at(within) + 2, top, at(d.spent), bottom);
      canvas.drawRect(excess, Paint()..color = scene.warn);
      paintHatch(
        canvas,
        RRect.fromRectXY(excess, 0, 0),
        scene.onWarn.withValues(alpha: 0.45),
        width: 1.5,
      );
    }
    if (d.kept > 0) {
      paintHatch(
        canvas,
        RRect.fromLTRBR(
          at(d.spent) + 2,
          top,
          at(d.spent + d.kept),
          bottom,
          Radius.zero,
        ),
        (d.left ?? 0) < 0 ? scene.warn : sky.routeSoft,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ApRoutePainter old) =>
      old.scene != scene ||
      old.sky != sky ||
      old.progress != progress ||
      old.selected != selected;
}
