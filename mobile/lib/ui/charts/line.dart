// 折線圖：總資產、股價、績效共用。
import 'package:flutter/widgets.dart';

import '../../generated/design_tokens.dart';
import '../../l10n.dart';
import 'chart_frame.dart';
import 'chart_parts.dart';
import 'chart_labels.dart';
import '../money_format.dart';
import 'chart_theme.dart';
import 'line_painter.dart';

/// 一條線。
@immutable
class ApLineSeries {
  const ApLineSeries({
    required this.name,
    required this.values,
    this.compare = false,
    this.color,
  });

  /// 圖例、讀數與報讀用的名稱。
  final String name;

  /// 和 `ApLine.dates` 一樣長。null 是缺資料，線會斷開，不當成 0。
  final List<num?> values;

  /// 拿來比較的線（大盤、上期）：灰色虛線、細一點。
  final bool compare;

  /// 預設第一條是主文字色，其他依序用分類色。
  final Color? color;
}

/// 水平參考線，例如「我的成本」。
@immutable
class ApLineRule {
  const ApLineRule({
    required this.value,
    required this.label,
    this.shade = true,
  });

  final num value;
  final String label;

  /// 線在它上面的部分鋪一層很淡的上漲色。只有一條線時有效。
  final bool shade;
}

/// 圖上的事件。
enum ApLineMarkKind { buy, sell, dividend }

@immutable
class ApLineMark {
  const ApLineMark({
    required this.index,
    required this.kind,
    this.value,
    this.count,
  });

  /// 在第幾個日期。
  final int index;
  final ApLineMarkKind kind;

  /// 成交價；沒給就放在線上。
  final num? value;

  /// 股數，標成「買 30」。
  final num? count;

  String label(bool hidden) {
    final word = switch (kind) {
      ApLineMarkKind.buy => trKey('uiAppChartBuy'),
      ApLineMarkKind.sell => trKey('uiAppChartSell'),
      ApLineMarkKind.dividend => trKey('uiAppChartDividend'),
    };
    return count == null || hidden ? word : '$word ${formatMoney(count!)}';
  }

  @override
  bool operator ==(Object other) =>
      other is ApLineMark &&
      other.index == index &&
      other.kind == kind &&
      other.value == value &&
      other.count == count;

  @override
  int get hashCode => Object.hash(index, kind, value, count);
}

/// 折線圖。直線連接每一點，不磨圓。
class ApLine extends StatelessWidget {
  const ApLine({
    super.key,
    required this.dates,
    required this.series,
    this.style = const ApNumberStyle.money(),
    this.monthly = false,
    this.rule,
    this.marks = const [],
    this.fromZero = false,
    this.heading,
    this.summary,
    this.semanticsSummary,
    this.height = 220,
    this.hidden = false,
    this.showTable = true,
    this.state = const ApChartState.ready(),
    this.emptyText,
    this.emptyAction,
    this.singleHint,
  }) : assert(series.length <= 4, '超過 4 條線就看不清楚');

  /// 每一點的日期，由舊到新。間隔可以不一樣，橫軸照實際的天數。
  final List<DateTime> dates;

  /// 1 到 4 條線，第一條是主角。
  final List<ApLineSeries> series;

  /// 金額、股價或百分比。
  final ApNumberStyle style;

  /// 每月一點。橫軸與讀數寫月份，不寫日期。
  final bool monthly;

  final ApLineRule? rule;
  final List<ApLineMark> marks;

  /// 縱軸從 0 開始，單一條線時底下會鋪一層淡色。
  final bool fromZero;

  /// 標題，和「看表格」同一列；外面已經有標題就不用給。
  final String? heading;

  /// 圖上方的一句結論，例如「比上月底 +42,180」。
  final String? summary;

  /// 報讀用的摘要；沒給就自動寫最新、最高、最低。
  final String? semanticsSummary;

  final double height;
  final bool hidden, showTable;
  final ApChartState state;
  final String? emptyText;
  final Widget? emptyAction;

  /// 只有一筆時的說明，例如「再有一個月的紀錄就能看趨勢」。
  final String? singleHint;

  String _full(num? v) => v == null
      ? trKey('uiAppChartMissing')
      : hidden
      ? hiddenAmount
      : style.full(v);

  String _date(int i) => monthly
      ? chartMonth(dates[i])
      : dates.last.difference(dates.first).inDays > 300
      ? '${dates[i].year}/${chartDay(dates[i])}'
      : chartDay(dates[i]);

  @override
  Widget build(BuildContext context) {
    final palette = ApChartTheme.of(context);
    assert(series.every((s) => s.values.length == dates.length));
    // 只留有資料的點來判斷「沒有資料」與「只有一筆」
    final filled = [
      for (var i = 0; i < dates.length; i++)
        if (series.any((s) => s.values[i] != null)) i,
    ];
    final colors = lineColors(series, palette);
    final only = filled.length == 1 ? filled.first : null;
    final scale = chartTextScale(context);

    return ApChartFrame(
      state: state,
      height: height + (scale - 1) * 60,
      count: dates.length,
      hasData: filled.isNotEmpty,
      heading: heading,
      summary: summary,
      hidden: hidden,
      emptyText: emptyText,
      emptyAction: emptyAction,
      initial: filled.lastOrNull,
      semanticsLabel: filled.isEmpty ? '' : _describeAll(filled),
      title: _date,
      readings: (i) => [
        for (final (n, s) in series.indexed)
          (
            color: series.length > 1 ? colors[n] : null,
            name: series.length > 1 ? s.name : null,
            value: _full(s.values[i]),
          ),
        for (final m in marks)
          if (m.index == i)
            (
              color: null,
              name: m.label(hidden),
              value: m.value == null ? '' : _full(m.value),
            ),
      ],
      single: only == null
          ? null
          : ApSinglePoint(
              title: _date(only),
              value: _full(series.map((s) => s.values[only]).nonNulls.first),
              color: colors.first,
              hint: singleHint,
            ),
      legend: series.length < 2 || _endLabelsFit(context, palette)
          ? null
          // 還沒選時寫最新的數值
          : (index) => ApLegend(
              items: [
                for (final (n, s) in series.indexed)
                  (
                    color: colors[n],
                    label: s.name,
                    value: _full(s.values[index ?? filled.last]),
                    style: s.compare
                        ? ApLegendStyle.dashed
                        : ApLegendStyle.line,
                  ),
              ],
            ),
      table: !showTable
          ? null
          : ApChartTable(
              columns: [
                trKey('uiAppChartDate'),
                for (final s in series) s.name,
              ],
              rows: [
                for (final i in filled.reversed)
                  [_date(i), for (final s in series) _full(s.values[i])],
              ],
            ),
      indexAt: (p, size) => _layout(context, palette, size).indexAt(p.dx),
      plot: (context, selected, progress) => LayoutBuilder(
        builder: (context, box) => CustomPaint(
          painter: ApLinePainter(
            layout: _layout(context, palette, box.biggest),
            palette: palette,
            selected: selected,
            progress: progress,
          ),
        ),
      ),
    );
  }

  bool _endLabelsFit(BuildContext context, ApPalette palette) {
    final width = MediaQuery.sizeOf(context).width;
    final scaler = MediaQuery.textScalerOf(context);
    final text = chartText(context, ApType.tiny, palette.text2);
    return width >= ApLayout.tablet &&
        series.every((s) => chartLabel(s.name, text, scaler).width <= 120);
  }

  ApLineLayout _layout(BuildContext context, ApPalette palette, Size size) =>
      ApLineLayout(
        size: size,
        dates: dates,
        series: series,
        colors: lineColors(series, palette),
        style: style,
        monthly: monthly,
        rule: rule,
        marks: marks,
        fromZero: fromZero,
        hidden: hidden,
        endLabels: series.length > 1 && _endLabelsFit(context, palette),
        axisText: chartText(context, ApType.tiny, palette.text3),
        strongText: chartText(
          context,
          ApType.sub,
          palette.text,
          FontWeight.w600,
        ),
        scaler: MediaQuery.textScalerOf(context),
      );

  String _describeAll(List<int> filled) {
    if (semanticsSummary != null) return semanticsSummary!;
    if (hidden) return '${series.first.name}，${trKey('uiAppChartHiddenNote')}';
    final main = series.first;
    final points = [
      for (final i in filled)
        if (main.values[i] != null) i,
    ];
    if (points.isEmpty) return main.name;
    final high = points.reduce(
      (a, b) => main.values[b]! > main.values[a]! ? b : a,
    );
    final low = points.reduce(
      (a, b) => main.values[b]! < main.values[a]! ? b : a,
    );
    return [
      ?summary,
      trKey('uiAppChartLineSummary', {
        'name': main.name,
        'latest': _full(main.values[points.last]),
        'high': '${_date(high)} ${_full(main.values[high])}',
        'low': '${_date(low)} ${_full(main.values[low])}',
      }),
      if (rule != null) '${rule!.label} ${_full(rule!.value)}',
    ].join('，');
  }
}

/// 每條線的顏色：主角用主文字色，比較用灰色，其他用分類色。
List<Color> lineColors(List<ApLineSeries> series, ApPalette palette) {
  // 分類色 1 和 4 在紅綠色盲下也分得開
  final extra = [palette.cat1, palette.cat4, palette.cat3];
  var used = 0;
  return [
    for (final (i, s) in series.indexed)
      s.color ??
          (s.compare
              ? palette.text3
              : i == 0
              ? palette.text
              : extra[used++ % extra.length]),
  ];
}

enum ApLegendStyle { box, hatched, line, dashed }

/// 圖例。放不下會換行。
class ApLegend extends StatelessWidget {
  const ApLegend({super.key, required this.items});
  final List<({Color color, String label, String? value, ApLegendStyle style})>
  items;

  @override
  Widget build(BuildContext context) {
    final palette = ApChartTheme.of(context);
    final text = chartText(context, ApType.tiny, palette.text2);
    return Wrap(
      spacing: 16,
      runSpacing: 4,
      children: [
        for (final item in items)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              switch (item.style) {
                ApLegendStyle.box => ApSwatch(color: item.color),
                ApLegendStyle.hatched => ApSwatch(
                  color: item.color,
                  hatched: true,
                ),
                _ => CustomPaint(
                  size: const Size(18, 10),
                  painter: _Dash(
                    item.color,
                    item.style == ApLegendStyle.dashed,
                  ),
                ),
              },
              const SizedBox(width: 6),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    text: item.label,
                    style: text,
                    children: [
                      if (item.value != null)
                        TextSpan(
                          text: ' ${item.value}',
                          style: text.copyWith(
                            color: palette.text,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _Dash extends CustomPainter {
  const _Dash(this.color, this.dashed);
  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height / 2)
      ..lineTo(size.width, size.height / 2);
    canvas.drawPath(
      dashed ? dashPath(path, 4, 3) : path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = dashed ? 1.5 : 2.25
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_Dash old) => old.color != color || old.dashed != dashed;
}
