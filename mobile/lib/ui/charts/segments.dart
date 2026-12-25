// 分段橫條加排序清單：花在哪裡、持股分布。取代圓餅圖。
import 'package:flutter/widgets.dart';

import '../../generated/design_tokens.dart';
import '../../l10n.dart';
import 'chart_frame.dart';
import 'chart_parts.dart';
import '../money_format.dart';
import 'chart_scrub.dart';
import 'chart_theme.dart';

@immutable
class ApSegment {
  const ApSegment({
    required this.id,
    required this.name,
    required this.value,
    required this.color,
  });

  /// 點選時帶回去的編號；「其他」是 null。
  final String? id;
  final String name;
  final num value;

  /// 跟著分類走，不跟名次走（用 `categoryStyle()` 給的顏色）。
  final Color color;
}

/// 整理成最多 [max] 名加「其他」。
///
/// - 由大到小，0 與負數不算。
/// - 小於 2% 的，和本來就叫「其他」的（灰色）併在一起排最後；只有一類時直接寫它的名字。
/// - 前幾名顏色一樣時，後面那個換成沒用到的分類色，只影響這張圖。
List<ApSegment> topSegments(
  List<ApSegment> items,
  ApPalette palette, {
  int max = 5,
  String Function(int count)? otherName,
}) {
  final sorted = [
    for (final s in items)
      if (s.value > 0) s,
  ]..sort((a, b) => b.value.compareTo(a.value));
  if (sorted.isEmpty) return const [];
  final total = sorted.fold<num>(0, (sum, s) => sum + s.value);
  final named = [
    for (final s in sorted)
      if (s.color != palette.catOther) s,
  ];
  var keep = named.isEmpty ? 0 : 1;
  while (keep < named.length &&
      keep < max &&
      named[keep].value / total >= 0.02) {
    keep++;
  }
  if (sorted.length - keep == 1 && named.length > keep && keep < max) keep++;
  final leading = named.take(keep).toList();
  final used = <Color>{};
  final out = <ApSegment>[];
  for (final s in leading) {
    var color = s.color;
    if (used.contains(color)) {
      final wanted = {for (final t in leading) t.color};
      color = palette.categories.firstWhere(
        (c) => !used.contains(c) && !wanted.contains(c),
        orElse: () => color,
      );
    }
    used.add(color);
    out.add(ApSegment(id: s.id, name: s.name, value: s.value, color: color));
  }
  final rest = [
    for (final s in sorted)
      if (!leading.contains(s)) s,
  ];
  if (rest.isNotEmpty) {
    out.add(
      ApSegment(
        id: rest.length == 1 ? rest.single.id : null,
        name: rest.length == 1
            ? rest.single.name
            : otherName?.call(rest.length) ??
                  trKey('uiAppChartOthers', {'count': rest.length}),
        value: rest.fold<num>(0, (sum, s) => sum + s.value),
        color: palette.catOther,
      ),
    );
  }
  return out;
}

/// 前 5 名加其他。橫條只看比例，名稱與金額寫在下面的清單。
class ApSegments extends StatelessWidget {
  const ApSegments({
    super.key,
    required this.items,
    this.max = 5,
    this.hidden = false,
    this.showList = true,
    this.showShare = false,
    this.onSelect,
    this.opensOthers = true,
    this.otherName,
    this.style = const ApNumberStyle.money(),
    this.state = const ApChartState.ready(),
    this.emptyText,
    this.emptyAction,
  });

  final List<ApSegment> items;
  final int max;
  final bool hidden;

  /// 只要橫條時設成 false。
  final bool showList;

  /// 金額前面多寫百分比。
  final bool showShare;

  /// 點一列要做什麼；「其他」帶的是 `id: null`。給了之後每列高 48。
  final ValueChanged<ApSegment>? onSelect;

  /// 「其他」那一列能不能點。
  final bool opensOthers;

  /// 「其他 N 類」要怎麼寫，持股可以改成「其他 3 檔」。
  final String Function(int count)? otherName;
  final ApNumberStyle style;
  final ApChartState state;
  final String? emptyText;
  final Widget? emptyAction;

  @override
  Widget build(BuildContext context) {
    final palette = ApChartTheme.of(context);
    final parts = topSegments(items, palette, max: max, otherName: otherName);
    if (parts.isEmpty) {
      return ApChartFrame(
        state: state,
        height: 160,
        count: 0,
        hasData: false,
        plot: (_, _, _) => const SizedBox.shrink(),
        indexAt: (_, _) => null,
        title: (_) => '',
        readings: (_) => const [],
        semanticsLabel: '',
        emptyText: emptyText ?? trKey('uiAppChartNoSpending'),
        emptyAction: emptyAction,
      );
    }
    final total = parts.fold<num>(0, (sum, s) => sum + s.value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (parts.length == 1)
          // 只有一類就沒有比例可看，直接說
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              trKey('uiAppChartAllOne', {'name': parts.single.name}),
              style: chartText(context, ApType.body, palette.text2),
            ),
          )
        else
          ExcludeSemantics(
            child: Padding(
              padding: EdgeInsets.only(bottom: showList ? 8 : 0),
              child: ApReveal(
                builder: (context, progress) => ClipRect(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    widthFactor: progress.clamp(0.001, 1),
                    child: SizedBox(
                      height: 12,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _SegmentPainter(
                          [for (final p in parts) p.value / total],
                          [for (final p in parts) p.color],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (showList)
          for (final (i, part) in parts.indexed) ...[
            if (i > 0 && onSelect != null)
              Container(height: 1, color: palette.line),
            _row(context, palette, part, part.value / total * 100),
          ],
      ],
    );
  }

  Widget _row(
    BuildContext context,
    ApPalette palette,
    ApSegment part,
    double share,
  ) {
    final percent = '${share < 1 ? '<1' : share.round()}%';
    final amount = hidden ? hiddenAmount : style.full(part.value);
    final tap = onSelect == null || (part.id == null && !opensOthers)
        ? null
        : () => onSelect!(part);
    return Semantics(
      container: true,
      button: tap != null,
      onTap: tap,
      label:
          '${part.name}，$amount，${trKey('uiAppChartShare', {'percent': percent})}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tap,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: onSelect == null ? 40 : ApLayout.touch,
          ),
          child: Row(
            children: [
              // 中文字的視覺中心比行高的中心低一點
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: ApSwatch(color: part.color),
              ),
              const SizedBox(width: 10),
              // 名稱可以換行，金額不能截斷
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    part.name,
                    style: chartText(context, ApType.body, palette.text),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              if (showShare) ...[
                Text(
                  percent,
                  style: chartText(context, ApType.sub, palette.text3),
                ),
                const SizedBox(width: 12),
              ],
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.5,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    amount,
                    style: chartText(
                      context,
                      ApType.body,
                      palette.text,
                      FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SegmentPainter extends CustomPainter {
  const _SegmentPainter(this.shares, this.colors);
  final List<double> shares;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (i, r) in segmentRects(shares, size.width).indexed) {
      final first = Radius.circular(i == 0 ? 6 : 3);
      final last = Radius.circular(i == shares.length - 1 ? 6 : 3);
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          r.$1,
          0,
          r.$2,
          size.height,
          topLeft: first,
          bottomLeft: first,
          topRight: last,
          bottomRight: last,
        ),
        Paint()..color = colors[i],
      );
    }
  }

  @override
  bool shouldRepaint(_SegmentPainter old) => true;
}

/// 每一段的左右位置，段與段之間空 3，再小也有 4 寬。
List<(double, double)> segmentRects(
  List<double> shares,
  double width, {
  double gap = 3,
  double least = 4,
}) {
  final room = width - gap * (shares.length - 1);
  final small = [for (final s in shares) s * room < least];
  final fixed = small.where((s) => s).length * least;
  final rest = [
    for (final (i, s) in shares.indexed)
      if (!small[i]) s,
  ].fold(0.0, (a, b) => a + b);
  var x = 0.0;
  return [
    for (final (i, s) in shares.indexed)
      () {
        final w = small[i] ? least : s / rest * (room - fixed);
        final out = (x, x + w);
        x += w + gap;
        return out;
      }(),
  ];
}
