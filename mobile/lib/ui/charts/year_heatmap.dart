// 一整年的週格：每一欄是一週，每一格是一天。
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../generated/design_tokens.dart';
import '../../l10n.dart';
import '../money_format.dart';
import 'chart_frame.dart';
import 'chart_parts.dart';
import 'chart_scale.dart';
import 'chart_theme.dart';
import 'heatmap.dart' show heatMix;

DateTime _day(String iso) => DateTime.parse('${iso}T00:00:00Z');

/// 格子的大小與位置，算法和網頁的 `components/charts/Heatmap.tsx` 相同。
/// 整年放不下時切成好幾段，不縮到看不清楚，也不用左右捲。
class ApYearGrid {
  ApYearGrid(this.from, this.to, this.width, this.scale);

  final DateTime from, to;
  final double width;

  /// 字級放大的倍數，左邊的星期與上面的月份要跟著長大。
  final double scale;

  static const gap = 3.0;

  /// 第一欄前面空幾格，星期一在最上面。
  late final int lead = from.weekday - 1;
  late final int days = to.difference(from).inDays + 1;
  late final int columns = ((lead + days) / 7).ceil();
  late final double gutter = (22 * scale).roundToDouble();
  late final double head = (20 * scale).roundToDouble();
  late final int blocks = math.max(
    1,
    (columns * 13 / math.max(1, width - gutter)).ceil(),
  );
  late final int perBlock = (columns / blocks).ceil();

  /// 格子最大 18；寬螢幕放大到一整年剛好排滿（最多 54 週）。
  late final double cell = math.min(
    math.max(18, (width - gutter + gap) / 54 - gap),
    math.max(4, (width - gutter + gap) / perBlock - gap),
  );
  late final double step = cell + gap;
  late final double blockHeight = head + 7 * step + 8;
  late final double height = blocks * blockHeight;

  DateTime dateOf(int index) => from.add(Duration(days: index));

  /// 第幾週的左上角。
  Offset column(int week) => Offset(
    gutter + week % perBlock * step,
    week ~/ perBlock * blockHeight + head,
  );

  Rect rect(int index) {
    final at = lead + index;
    return (column(at ~/ 7) + Offset(0, at % 7 * step)) & Size.square(cell);
  }

  /// 這個位置是第幾天，不在格子上時是 null。
  int? indexAt(Offset p) {
    final block = (p.dy / blockHeight).floor();
    final week = ((p.dx - gutter) / step).floor();
    final row = ((p.dy - block * blockHeight - head) / step).floor();
    if (block < 0 || block >= blocks) return null;
    if (week < 0 || week >= perBlock || row < 0 || row > 6) return null;
    final index = (block * perBlock + week) * 7 + row - lead;
    return index < 0 || index >= days ? null : index;
  }

  /// 要寫月份的那幾週：裡面有 1 號，或第一週就在上半個月。
  Iterable<(int week, int month)> get months sync* {
    if (from.day < 15) yield (0, from.month);
    for (
      var first = DateTime.utc(from.year, from.month + 1);
      !first.isAfter(to);
      first = DateTime.utc(first.year, first.month + 1)
    ) {
      yield ((lead + first.difference(from).inDays) ~/ 7, first.month);
    }
  }
}

/// 一整年每天的收入或支出。深淺依「有紀錄的日子」排名分五級。
///
/// [amounts] 裡的 0 是有紀錄、剛好抵銷成 0，用最淺的顏色，也算一天。
class ApYearHeatmap extends StatelessWidget {
  const ApYearHeatmap({
    super.key,
    required this.from,
    required this.to,
    required this.amounts,
    required this.today,
    this.income = false,
    this.currency = 'TWD',
    this.total,
    this.hidden = false,
    this.picked,
    this.onSelected,
    this.onOpenDay,
    this.state = const ApChartState.ready(),
  });

  /// 都是 `2026-12-24`。
  final String from, to, today;
  final Map<String, num> amounts;

  /// 收入用藍色，文字也改成「沒有收入」。
  final bool income;
  final String currency;

  /// 伺服器算好的合計。每天的金額捨入過時，才會和其他地方相同。
  final num? total;
  final bool hidden;

  /// 選好的那一天，會一直有外框。
  final String? picked;
  final ValueChanged<String>? onSelected;

  /// 打開那一天的明細：同一天再點一次，或按 Enter。沒有紀錄的日子不會呼叫。
  final ValueChanged<String>? onOpenDay;
  final ApChartState state;

  String _money(num v) =>
      hidden ? hiddenAmount : formatMoney(v, currency: currency);

  static String _iso(DateTime d) => d.toIso8601String().substring(0, 10);

  /// `12/24 週四`，不是今年才寫年份：最近一年會跨兩個年份。
  String _name(DateTime d) =>
      '${d.year == _day(today).year ? '' : '${d.year}/'}${chartDay(d)}';

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final palette = ApChartTheme.of(context);
      final scale = chartTextScale(context);
      final grid = ApYearGrid(_day(from), _day(to), box.maxWidth, scale);
      final dates = [for (var i = 0; i < grid.days; i++) _iso(grid.dateOf(i))];
      final values = [for (final date in dates) amounts[date]];
      final levels = [
        for (final (i, level) in heatLevels(values).indexed)
          level ?? (values[i] == 0 ? 0 : null),
      ];
      final recorded = [
        for (final (i, level) in levels.indexed)
          if (level != null) i,
      ];
      String says(int i) => levels[i] != null
          ? _money(values[i]!)
          : trKey(
              dates[i].compareTo(today) > 0
                  ? 'uiChartNotYet'
                  : income
                  ? 'uiChartNoIncome'
                  : 'uiChartNoSpend',
            );
      final sum = total ?? values.nonNulls.fold<num>(0, (sum, v) => sum + v);
      final now = dates.indexOf(today);
      final legend = 20 * scale;
      return ApChartFrame(
        state: state,
        height: grid.height + legend,
        count: grid.days,
        hasData: true,
        hidden: hidden,
        summary: recorded.isEmpty
            ? trKey(income ? 'uiChartNoIncomeYet' : 'uiChartNoSpendYet')
            : '${trKey('uiChartTotal')} ${_money(sum)}・'
                  '${trKey(income ? 'uiChartIncomeDays' : 'uiChartSpentDays', {'count': recorded.length})}',
        initial: now < 0 ? grid.days - 1 : now,
        onSelected: onSelected == null ? null : (i) => onSelected!(dates[i]),
        onActivate: onOpenDay == null
            ? null
            : (i) {
                if (levels[i] != null) onOpenDay!(dates[i]);
              },
        title: (i) => _name(grid.dateOf(i)),
        readings: (i) => [(color: null, name: null, value: says(i))],
        semanticsLabel: _summary(grid, recorded, values, sum),
        table: recorded.isEmpty
            ? null
            : ApChartTable(
                columns: [trKey('uiChartDate'), trKey('uiChartAmount')],
                rows: [
                  for (final i in recorded.reversed)
                    [dates[i].replaceAll('-', '/'), _money(values[i]!)],
                ],
              ),
        indexAt: (p, _) => grid.indexAt(p),
        plot: (context, selected, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: grid.height,
              child: CustomPaint(
                painter: _YearPainter(
                  grid: grid,
                  levels: levels,
                  now: now,
                  selected: selected ?? dates.indexOf(picked ?? ''),
                  palette: palette,
                  tone: income ? palette.income : palette.expenseChart,
                  text: chartText(context, ApType.tiny, palette.text2),
                  scaler: MediaQuery.textScalerOf(context),
                ),
              ),
            ),
            SizedBox(
              height: legend,
              child: ExcludeSemantics(child: _scale(context, palette, scale)),
            ),
          ],
        ),
      );
    },
  );

  /// 「少 □□□□□□ 多」。
  Widget _scale(BuildContext context, ApPalette palette, double scale) {
    final text = chartText(context, ApType.tiny, palette.text2);
    final tone = income ? palette.income : palette.expenseChart;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerEnd,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(trKey('uiChartLess'), style: text),
          const SizedBox(width: 6),
          for (final level in [null, 0, 1, 2, 3, 4])
            Container(
              width: 12 * scale,
              height: 12 * scale,
              margin: const EdgeInsets.only(right: 3),
              decoration: BoxDecoration(
                color: _shade(palette, tone, level),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          const SizedBox(width: 3),
          Text(trKey('uiChartMore'), style: text),
        ],
      ),
    );
  }

  String _summary(
    ApYearGrid grid,
    List<int> recorded,
    List<num?> values,
    num sum,
  ) {
    if (recorded.isEmpty) return trKey('uiChartEmpty');
    final most = recorded.reduce((a, b) => values[b]! > values[a]! ? b : a);
    // 隱藏金額時報讀的是「金額已隱藏」，不是念出圓點。
    String say(num v) => hidden ? trKey('uiAppAmountHidden') : _money(v);
    return trKey(income ? 'uiChartHeatIncomeSummary' : 'uiChartHeatSummary', {
      'count': recorded.length,
      'total': say(sum),
      'day': _name(grid.dateOf(most)),
      'most': say(values[most]!),
    });
  }
}

Color _shade(ApPalette palette, Color tone, int? level) => level == null
    ? palette.surface2
    : Color.lerp(palette.surface, tone, heatMix[level])!;

class _YearPainter extends CustomPainter {
  const _YearPainter({
    required this.grid,
    required this.levels,
    required this.now,
    required this.selected,
    required this.palette,
    required this.tone,
    required this.text,
    required this.scaler,
  });

  final ApYearGrid grid;
  final List<int?> levels;

  /// 今天與選到的是第幾天，沒有時是 -1。
  final int now, selected;
  final ApPalette palette;
  final Color tone;
  final TextStyle text;
  final TextScaler scaler;

  TextPainter _words(String words) => TextPainter(
    text: TextSpan(text: words, style: text),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final cell = grid.cell;
    for (var block = 0; block < grid.blocks; block++) {
      for (final row in [0, 2, 4]) {
        final words = _words('一二三四五六日'[row]);
        final middle =
            block * grid.blockHeight + grid.head + row * grid.step + cell / 2;
        words
          ..paint(canvas, Offset(0, middle - words.height / 2))
          ..dispose();
      }
    }
    for (final (week, month) in grid.months) {
      final words = _words(trKey('uiChartMonth', {'month': month}));
      final at = grid.column(week);
      // 最右邊的一欄放不下，改成靠右對齊。
      final x = math.min(at.dx, size.width - words.width);
      words
        ..paint(canvas, Offset(x, at.dy - words.height - 3 * grid.scale))
        ..dispose();
    }
    final round = Radius.circular(math.min(4, cell / 3));
    for (final (i, level) in levels.indexed) {
      final shape = RRect.fromRectAndRadius(grid.rect(i), round);
      if (level == null && now >= 0 && i > now) {
        canvas.drawRRect(shape.deflate(.5), _line(palette.line, 1));
      } else {
        canvas.drawRRect(shape, Paint()..color = _shade(palette, tone, level));
      }
    }
    for (final (i, color) in [
      (now, palette.text),
      (selected, palette.accentText),
    ]) {
      if (i < 0) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(grid.rect(i), round).inflate(.5),
        _line(color, 2),
      );
    }
  }

  static Paint _line(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width;

  @override
  bool shouldRepaint(_YearPainter old) =>
      old.selected != selected ||
      old.now != now ||
      old.tone != tone ||
      old.palette != palette ||
      old.text != text ||
      old.scaler != scaler ||
      old.levels != levels ||
      old.grid.width != grid.width;
}
