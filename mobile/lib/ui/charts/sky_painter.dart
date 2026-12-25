// 天空的向量圖：漸層、雲絲、星星、遠山。形狀固定，每次開都一樣。
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../generated/design_tokens.dart';

/// 固定種子的亂數，和設計稿、網頁用同一個公式。
class _Dice {
  _Dice(this._seed);
  int _seed;
  double call() => (_seed = _seed * 16807 % 2147483647) / 2147483647;
}

class ApSkyPainter extends CustomPainter {
  const ApSkyPainter({
    required this.sky,
    required this.ground,
    this.clear = const [],
    this.clouds,
  });

  final ApSky sky;

  /// 頁面底色，最前面那座山用這個顏色，天空到那裡結束。
  final Color ground;

  /// 有文字的地方，不放星星。
  final List<Rect> clear;

  /// 雲的位置（寬與高的比例）和長度。沒給就用首頁的，那裡避開了大數字。
  final List<({double x, double y, double reach})>? clouds;

  bool get _night => sky == ApSky.night;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    canvas.drawRect(
      all,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: sky.colors,
          stops: sky.stops,
        ).createShader(all),
    );
    canvas.save();
    canvas.clipRect(all);
    _night ? _stars(canvas, size) : _clouds(canvas, size);
    _ridges(canvas, size);
    canvas.restore();
  }

  // 幾絲很薄的卷雲，邊緣用漸層淡掉，不用模糊濾鏡。
  void _clouds(Canvas canvas, Size size) {
    final wide = size.width >= ApLayout.tablet;
    void wisp(double cx, double cy, double reach, double strength) {
      const strands = [
        (dx: 0.0, dy: 0.0, k: 1.0, h: 5.5, o: 0.50),
        (dx: 0.34, dy: -7.0, k: 0.62, h: 3.2, o: 0.58),
        (dx: -0.30, dy: 6.0, k: 0.52, h: 2.6, o: 0.48),
        (dx: 0.58, dy: 3.5, k: 0.34, h: 1.8, o: 0.42),
        (dx: -0.62, dy: -3.0, k: 0.28, h: 1.6, o: 0.34),
      ];
      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(-3 * math.pi / 180);
      for (final s in strands) {
        canvas.save();
        canvas.translate(s.dx * reach, s.dy);
        canvas.scale(reach * s.k, s.h);
        canvas.drawCircle(
          Offset.zero,
          1,
          Paint()
            ..shader = ui.Gradient.radial(
              Offset.zero,
              1,
              [
                for (final a in const [1.0, 0.55, 0.0])
                  ApSky.planeBody.withValues(alpha: a * s.o * strength),
              ],
              const [0, 0.45, 1],
            ),
        );
        canvas.restore();
      }
      canvas.restore();
    }

    if (clouds case final clouds?) {
      for (final (:x, :y, :reach) in clouds) {
        wisp(size.width * x, size.height * y, reach, 1);
      }
    } else if (wide) {
      wisp(size.width * 0.60, size.height * 0.24, 112, 1);
      wisp(size.width * 0.80, size.height * 0.40, 66, 0.85);
    } else {
      wisp(size.width * 0.77, size.height * 0.335, 78, 1);
    }
  }

  void _stars(Canvas canvas, Size size) {
    final dice = _Dice(11);
    final count = (size.width * size.height / 3800).round();
    final paint = Paint();
    for (var i = 0; i < count; i++) {
      final at = Offset(
        dice() * size.width,
        math.pow(dice(), 1.15) * size.height * 0.72,
      );
      final radius = 0.45 + math.pow(dice(), 3.2) * 1.05;
      final glow = 0.22 + dice() * 0.6;
      if (clear.any((r) => r.contains(at))) continue;
      // 越靠近地平線越淡
      final fade = 1 - at.dy / size.height * 0.75;
      canvas.drawCircle(
        at,
        radius,
        paint..color = sky.text.withValues(alpha: glow * fade),
      );
    }
  }

  // 兩層山稜，前面再一座和頁面同色的山。天空在那條稜線結束，不用漸層淡出：
  // 深色淡到淺色，中間一定會有一段灰。
  void _ridges(Canvas canvas, Size size) {
    final wide = size.width >= ApLayout.tablet;
    final far = wide
        ? const [
            Offset(0, 40),
            Offset(0.07, 22),
            Offset(0.16, 44),
            Offset(0.27, 30),
            Offset(0.4, 52),
            Offset(0.55, 34),
            Offset(0.63, 26),
            Offset(0.74, 48),
            Offset(0.88, 24),
            Offset(1, 38),
          ]
        : const [
            Offset(0, 50),
            Offset(0.16, 60),
            Offset(0.36, 64),
            Offset(0.6, 56),
            Offset(0.8, 43),
            Offset(1, 53),
          ];
    final near = wide
        ? const [
            Offset(0, 62),
            Offset(0.12, 50),
            Offset(0.24, 68),
            Offset(0.46, 56),
            Offset(0.6, 70),
            Offset(0.8, 54),
            Offset(1, 60),
          ]
        : const [
            Offset(0, 68),
            Offset(0.22, 74),
            Offset(0.5, 69),
            Offset(0.75, 76),
            Offset(1, 66),
          ];
    final front = wide
        ? const [
            Offset(0, 84),
            Offset(0.1, 77),
            Offset(0.24, 86),
            Offset(0.4, 78),
            Offset(0.56, 87),
            Offset(0.7, 77),
            Offset(0.86, 85),
            Offset(1, 79),
          ]
        : const [
            Offset(0, 84),
            Offset(0.2, 78),
            Offset(0.46, 86),
            Offset(0.74, 79),
            Offset(1, 85),
          ];
    final top = size.height - 100;
    // 深色的天空接到淺色的頁面時，山維持原來的顏色，其他時段山腳有一點霧
    final mist = _night && ground.computeLuminance() > 0.5 ? 0.0 : 0.6;
    void ridge(List<Offset> peaks, double rough, int seed, Color c, double? y) {
      final dice = _Dice(seed);
      var points = [for (final p in peaks) Offset(p.dx * size.width, p.dy)];
      for (var k = 0, r = rough; k < 5; k++, r *= 0.52) {
        points = [
          for (var i = 0; i < points.length; i++) ...[
            points[i],
            if (i < points.length - 1)
              (points[i] + points[i + 1]) / 2 + Offset(0, (dice() - 0.5) * r),
          ],
        ];
      }
      final path = Path()..moveTo(0, size.height);
      for (final p in points) {
        path.lineTo(p.dx, top + p.dy);
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      final paint = Paint()..color = c;
      if (y != null) {
        paint.shader = ui.Gradient.linear(
          Offset(0, top + y),
          Offset(0, top + 88),
          [c, Color.lerp(c, ground, mist)!],
        );
      }
      canvas.drawPath(path, paint);
    }

    ridge(far, 15, 7919, sky.ridgeFar, 20);
    ridge(near, 9, 104729, sky.ridgeNear, 48);
    ridge(front, 3, 15485863, ground, null);
  }

  @override
  bool shouldRepaint(ApSkyPainter old) =>
      old.sky != sky ||
      old.ground != ground ||
      old.clouds != clouds || !_same(old.clear, clear);

  static bool _same(List<Rect> a, List<Rect> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
