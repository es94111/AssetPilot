// 圖上文字的量測與排位：每個標籤有幾個候選位置，不能壓到線、飛機或別的標籤。
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// 量好大小、準備畫在圖上的一行（或數行）文字。
TextPainter chartLabel(
  String text,
  TextStyle style,
  TextScaler scaler, {
  TextAlign align = TextAlign.left,
}) => TextPainter(
  text: TextSpan(text: text, style: style),
  textAlign: align,
  textDirection: TextDirection.ltr,
  textScaler: scaler,
)..layout();

/// 要放到圖上的標籤。
class ApLabelRequest {
  const ApLabelRequest(
    this.id,
    this.painter,
    this.spots, {
    this.ignore = const {},
    this.group,
    this.pad = 0,
  });

  /// 用來查放在哪裡，例如 `today`。
  final String id;

  /// 同一組只會放一個，排前面的先試。用在「兩行放不下就只寫一行」。
  final String? group;

  /// 左右多留的空間，給有底色的標籤用。
  final double pad;
  final TextPainter painter;

  /// 左上角的候選位置，照喜歡的順序。
  final List<Offset> spots;

  /// 真的放不下時，可以壓到哪些線（用線的名稱）。
  final Set<String> ignore;
}

/// 放好的標籤。
class ApPlacedLabel {
  const ApPlacedLabel(this.id, this.painter, this.offset, [this.pad = 0]);
  final String id;
  final TextPainter painter;
  final Offset offset;
  final double pad;

  /// 佔的範圍，包含左右的底色。
  Rect get rect => Rect.fromLTRB(
    offset.dx - pad,
    offset.dy,
    offset.dx + painter.width + pad,
    offset.dy + painter.height,
  );
}

/// 沿著路徑每隔幾點取一個位置，拿來判斷文字有沒有壓到線。
List<Offset> samplePath(Path path, {double every = 3}) => [
  for (final metric in path.computeMetrics()) ...[
    for (var d = 0.0; d < metric.length; d += every)
      metric.getTangentForOffset(d)!.position,
    metric.getTangentForOffset(metric.length)!.position,
  ],
];

/// 依重要性一個一個放。放不下的直接省略，由報讀文字補上。
///
/// 先找完全不碰到任何東西的位置，找不到再試可以壓在 `ignore` 那些線上的位置。
/// 標籤之間不管怎樣都不會疊在一起。
List<ApPlacedLabel> placeLabels(
  List<ApLabelRequest> requests, {
  required Rect bounds,
  Map<String, List<Offset>> lines = const {},
  List<Rect> blocks = const [],
  double gap = 3,
}) {
  final placed = <ApPlacedLabel>[];
  final done = <String>{};
  bool free(Rect rect, Set<String> ignore) {
    if (rect.left < bounds.left - 0.5 ||
        rect.right > bounds.right + 0.5 ||
        rect.top < bounds.top - 0.5 ||
        rect.bottom > bounds.bottom + 0.5) {
      return false;
    }
    if (placed.any((p) => p.rect.inflate(gap).overlaps(rect))) return false;
    if (blocks.any((b) => b.overlaps(rect))) return false;
    final near = rect.inflate(gap);
    return !lines.entries.any(
      (line) => !ignore.contains(line.key) && line.value.any(near.contains),
    );
  }

  for (final request in requests) {
    if (done.contains(request.group)) continue;
    final size = request.painter.size;
    for (final ignore in [
      const <String>{},
      if (request.ignore.isNotEmpty) request.ignore,
    ]) {
      final spot = request.spots
          .where(
            (s) => free(
              Rect.fromLTRB(
                s.dx - request.pad,
                s.dy,
                s.dx + size.width + request.pad,
                s.dy + size.height,
              ),
              ignore,
            ),
          )
          .firstOrNull;
      if (spot != null) {
        placed.add(
          ApPlacedLabel(request.id, request.painter, spot, request.pad),
        );
        if (request.group != null) done.add(request.group!);
        break;
      }
    }
  }
  return placed;
}

/// 線在 [left] 到 [right] 之間最高的位置（y 最小）；這一段沒有線時是 null。
double? highestY(Iterable<Offset> points, double left, double right) {
  double? top;
  for (final p in points) {
    if (p.dx >= left && p.dx <= right) top = math.min(top ?? p.dy, p.dy);
  }
  return top;
}

/// 虛線與點線。[offset] 是從哪裡開始，讓飛機前面留空。
Path dashPath(Path path, double on, double off, {double offset = 0}) {
  final out = Path();
  for (final metric in path.computeMetrics()) {
    for (var d = offset; d < metric.length; d += on + off) {
      out.addPath(
        metric.extractPath(d, math.min(d + on, metric.length)),
        Offset.zero,
      );
    }
  }
  return out;
}

/// 沿著曲線的等距圓點。
List<Offset> dotsAlong(Path path, double every, {double offset = 0}) => [
  for (final metric in path.computeMetrics())
    for (var d = offset; d < metric.length; d += every)
      metric.getTangentForOffset(d)!.position,
];

/// 斜線底紋，畫在 [clip] 裡面。
void paintHatch(
  Canvas canvas,
  RRect clip,
  Color color, {
  double width = 2,
  double every = 5,
}) {
  if (clip.width <= 0 || clip.height <= 0) return;
  final paint = Paint()
    ..color = color
    ..strokeWidth = width;
  canvas.save();
  canvas.clipRRect(clip);
  final lean = clip.height * 0.47;
  for (var x = clip.left - lean; x < clip.right + lean; x += every) {
    canvas.drawLine(
      Offset(x, clip.bottom + 1),
      Offset(x + lean, clip.top - 1),
      paint,
    );
  }
  canvas.restore();
}

/// 文字外面描一圈卡片色，壓在線上也看得清楚
void paintHaloLabel(Canvas canvas, ApPlacedLabel label, Color halo) {
  final span = label.painter.text! as TextSpan;
  TextPainter(
      text: TextSpan(
        text: span.text,
        style: span.style!.copyWith(
          color: null,
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4
            ..strokeJoin = StrokeJoin.round
            ..color = halo,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: label.painter.textScaler,
    )
    ..layout()
    ..paint(canvas, label.offset);
  label.painter.paint(canvas, label.offset);
}
