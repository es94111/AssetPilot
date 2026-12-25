// 俯視的小飛機，金色翅膀和標誌上那對一樣。
import 'package:flutter/widgets.dart';

import '../../generated/design_tokens.dart';

// 48×48 的畫布，中心在 (24,24)，機頭朝右。座標和設計稿相同。
final Path _tail = Path()
  ..addPolygon(const [
    Offset(10.5, 21.5),
    Offset(6.6, 14.2),
    Offset(3.4, 14.2),
    Offset(5.6, 24),
    Offset(3.4, 33.8),
    Offset(6.6, 33.8),
    Offset(10.5, 26.5),
  ], true);
final Path _wings = Path()
  ..addPolygon(const [
    Offset(29.5, 21),
    Offset(18.6, 4.6),
    Offset(13.4, 4.6),
    Offset(18.2, 21),
    Offset(18.2, 27),
    Offset(13.4, 43.4),
    Offset(18.6, 43.4),
    Offset(29.5, 27),
  ], true);
final Path _body = Path()
  ..moveTo(4.6, 24)
  ..cubicTo(4.6, 21.6, 6.4, 20.2, 9, 20.2)
  ..lineTo(33, 20.2)
  ..cubicTo(39.6, 20.2, 45, 22, 45, 24)
  ..cubicTo(45, 26, 39.6, 27.8, 33, 27.8)
  ..lineTo(9, 27.8)
  ..cubicTo(6.4, 27.8, 4.6, 26.4, 4.6, 24)
  ..close();
final Path _window = Path()
  ..moveTo(35.4, 21.2)
  ..cubicTo(37, 22.8, 37, 25.2, 35.4, 26.8);

/// 把飛機畫在 [center]，[angle] 是弧度，[size] 是寬。[line] 是外框的顏色。
void paintPlane(
  Canvas canvas,
  Offset center,
  double angle,
  double size,
  Color line,
) {
  final stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.4
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round
    ..color = line;
  canvas
    ..save()
    ..translate(center.dx, center.dy)
    ..rotate(angle)
    ..scale(size / 48)
    ..translate(-24, -24);
  final wing = Paint()..color = ApSky.planeWing;
  for (final part in [_tail, _wings]) {
    canvas
      ..drawPath(part, wing)
      ..drawPath(part, stroke);
  }
  canvas
    ..drawPath(_body, Paint()..color = ApSky.planeBody)
    ..drawPath(_body, stroke)
    ..drawPath(_window, stroke..strokeWidth = 2)
    ..restore();
}
