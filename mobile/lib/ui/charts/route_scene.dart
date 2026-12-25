// 航線上的文字與排位。
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'chart_labels.dart';
import 'route_data.dart';

/// 航線上要寫的字，已經處理好隱藏金額。null 就是不需要。
class ApRouteTexts {
  const ApRouteTexts({
    this.budget,
    this.budgetShort,
    this.over,
    this.today,
    this.compare,
    this.previous,
    this.lastDay,
    this.axis = const {},
    this.days = const {},
  });

  final String? budget, budgetShort, today, compare, previous, lastDay;

  /// 超出多少，寫在飛機旁邊的琥珀色標籤裡。
  final String? over;

  /// 橫線：金額 → 文字，寬的畫面才有。
  final Map<double, String> axis;

  /// 橫軸的日期：幾號 → 文字。
  final Map<int, String> days;
}

/// 排好位置、隨時可以畫的航線。
class ApRouteScene {
  ApRouteScene({
    required this.geometry,
    required this.texts,
    required this.style,
    required this.strong,
    required this.scaler,
    required this.origin,
    required this.noteRect,
    required this.planeSize,
    required this.dotGap,
    required this.warn,
    required this.onWarn,
  }) {
    _place();
  }

  final ApRouteGeometry geometry;
  final ApRouteTexts texts;
  final TextStyle style, strong;
  final TextScaler scaler;

  /// 圖的頂端在元件裡的位置，上面是那句話。
  final double origin;

  /// 那句話佔的範圍（以圖頂端為 0）。
  final Rect noteRect;
  final double planeSize, dotGap;

  /// 超出預算用的琥珀色。
  final Color warn;

  /// 琥珀色標籤上的字。
  final Color onWarn;

  late final List<ApPlacedLabel> labels;
  late final Path flownPath = geometry.flown.toPath();
  late final Path? previousPath = geometry.previous == null
      ? null
      : dashPath(geometry.previous!.toPath(), 5, 5);
  late final List<Offset> planDots = geometry.plan == null
      ? const []
      : dotsAlong(
          geometry.plan!.toPath(),
          dotGap,
          offset: planeSize * 0.55 + dotGap / 2,
        );

  double get _w => geometry.width;
  double get _h => geometry.height;

  static const _barGap = 5.0;

  void _place() {
    final g = geometry;
    final flown = samplePath(flownPath);
    final prev = g.previous == null
        ? const <Offset>[]
        : samplePath(g.previous!.toPath());
    final plan = g.plan == null
        ? const <Offset>[]
        : samplePath(g.plan!.toPath());
    final plane = g.plane;
    final todayLine = [
      if (plane != null)
        for (var y = plane.dy; y <= _h; y += 3) Offset(plane.dx, y),
    ];
    final budgetLine = [
      if (g.budgetY != null)
        for (var x = 0.0; x <= _w; x += 3) Offset(x, g.budgetY!),
    ];
    final everything = [...flown, ...prev, ...plan, ...budgetLine];
    TextPainter text(String s, {bool bold = false}) =>
        chartLabel(s, bold ? strong : style, scaler);

    final requests = <ApLabelRequest>[];
    void add(
      String id,
      TextPainter p,
      List<Offset> spots, [
      Set<String> ignore = const {},
      double pad = 0,
    ]) => requests.add(ApLabelRequest(id, p, spots, ignore: ignore, pad: pad));

    // 1. 超出多少
    if (texts.over != null) {
      final p = chartLabel(texts.over!, strong.copyWith(color: onWarn), scaler);
      // 標籤有底色，左右各多留 8、上下 2
      final at = plane ?? g.flown.points.last;
      final width = p.width + 16;
      final up = at.dy - planeSize * 0.6 - p.height - 2;
      final center = (at.dx - width / 2).clamp(0.0, math.max(0.0, _w - width));
      add(
        'over',
        p,
        [
          for (final (x, y) in [
            (center.toDouble(), up),
            (_w - width, up),
            (at.dx - planeSize * 0.6 - width, up + 6),
            (_w - width, at.dy + planeSize * 0.6),
            (at.dx - planeSize * 0.6 - width, at.dy + planeSize * 0.6),
          ])
            Offset(x + 8, y),
        ],
        const {'previous', 'budget', 'plan'},
        8,
      );
    }

    // 2. 預算
    if (texts.budget != null) {
      var p = text(texts.budget!, bold: true);
      final target = g.target;
      final y = target?.dy ?? g.budgetY!;
      if (p.width > _w * 0.6 && texts.budgetShort != null) {
        p = text(texts.budgetShort!, bold: true);
      }
      final above = y - p.height - (target == null ? 4 : 10);
      final below = y + (target == null ? 4 : 10);
      add(
        'budget',
        p,
        [
          Offset(target == null ? 0 : _w - p.width, above),
          Offset(target == null ? _w - p.width : _w - p.width - 14, above),
          Offset(_w - p.width - 14, y - p.height / 2),
          Offset(0, below),
          Offset(_w - p.width, below),
          Offset((_w - p.width) / 2, above),
        ],
        const {'previous'},
      );
    }

    // 3. 今天，與上月同期的比較。兩行放不下時只留「今天」，比較的句子由報讀文字補上
    final anchor = plane?.dx ?? _w;
    void today(String id, TextAlign align, List<Offset> Function(Size) spots) {
      final lines = [
        if (texts.today != null) TextSpan(text: texts.today, style: strong),
        if (texts.compare != null) TextSpan(text: texts.compare, style: style),
      ];
      if (lines.isEmpty || (id.startsWith('one') && lines.length < 2)) return;
      final p = TextPainter(
        text: TextSpan(
          children: id.startsWith('one')
              ? [lines.first]
              : [
                  for (final (i, line) in lines.indexed) ...[
                    if (i > 0) const TextSpan(text: '\n'),
                    line,
                  ],
                ],
        ),
        textAlign: align,
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout(maxWidth: math.max(120, _w));
      requests.add(
        ApLabelRequest(
          'today-$id',
          p,
          spots(p.size),
          ignore: const {'previous'},
          group: 'today',
        ),
      );
    }

    final beside = planeSize * 0.62 + 4;
    double over(double x, Size s) =>
        (highestY(everything, x - 4, x + s.width + 4) ?? _h) - s.height - 6;
    double floor(Size s) => _h - _barGap - s.height;
    for (final lines in const ['both', 'one']) {
      today('$lines-left', TextAlign.right, (s) {
        final x = anchor - 10 - s.width;
        return [
          Offset(x, floor(s)),
          Offset(anchor - beside - s.width, floor(s)),
        ];
      });
      today(
        '$lines-right',
        TextAlign.left,
        (s) => [
          Offset(anchor + 10, floor(s)),
          Offset(anchor + beside, floor(s)),
        ],
      );
      today('$lines-left-over', TextAlign.right, (s) {
        final x = anchor - 10 - s.width;
        return [Offset(x, over(x, s))];
      });
      today('$lines-right-over', TextAlign.left, (s) {
        final x = anchor + 10;
        return [
          Offset(x, over(x, s)),
          if (plane != null)
            Offset(
              math.max(0, anchor - planeSize / 2),
              plane.dy - planeSize * 0.62 - s.height,
            ),
          Offset(0, floor(s)),
          Offset(0, over(0, s)),
        ];
      });
    }

    // 4. 上月
    if (texts.previous != null && prev.isNotEmpty) {
      final p = text(texts.previous!);
      final end = prev.last;
      final right = math.min(_w, end.dx + 12) - p.width;
      add('previous', p, [
        Offset(right, end.dy + 10),
        Offset(right, end.dy - p.height - 8),
        for (final f in const [0.8, 0.65, 0.5, 0.35, 0.2]) ...[
          Offset(_w * f, g.previous!.yAt(_w * f) + 10),
          Offset(_w * f, g.previous!.yAt(_w * f + p.width / 2) - p.height - 10),
        ],
      ]);
    }

    // 5. 月底與其他日期
    if (texts.lastDay != null) {
      final p = text(texts.lastDay!);
      add('lastDay', p, [Offset(_w - p.width, _h - _barGap - p.height)]);
    }
    for (final e in texts.days.entries) {
      final p = text(e.value);
      add('day${e.key}', p, [
        Offset(g.x(e.key) - p.width / 2, _h - _barGap - p.height),
      ]);
    }

    // 6. 橫線的金額
    for (final e in texts.axis.entries) {
      final p = text(e.value), y = g.y(e.key);
      add('axis${e.key}', p, [Offset(0, y - p.height - 3), Offset(0, y + 3)]);
    }

    labels = placeLabels(
      requests,
      bounds: Rect.fromLTRB(0, -origin, _w, _h - 2),
      lines: {
        'flown': flown,
        'plan': plan,
        'previous': prev,
        'today': todayLine,
        'budget': budgetLine,
      },
      blocks: [
        if (!noteRect.isEmpty) noteRect,
        if (plane != null)
          Rect.fromCenter(
            center: plane,
            width: planeSize,
            height: planeSize * 0.95,
          ),
        if (g.target != null) Rect.fromCircle(center: g.target!, radius: 8),
      ],
    );
  }

  bool shows(String id) => labels.any((l) => l.id == id);
}
