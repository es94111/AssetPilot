// 單月月曆格：哪幾天花得多。
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../generated/design_tokens.dart';
import '../../l10n.dart';
import 'chart_frame.dart';
import 'chart_parts.dart';
import '../money_format.dart';
import 'chart_scale.dart';
import 'chart_theme.dart';

/// 每一級混進多少支出色或收入色，和網頁相同。
const heatMix = [0.09, 0.18, 0.28, 0.39, 0.51];

/// 月曆格的位置，星期一在最左邊。
class ApMonthGrid {
  ApMonthGrid(this.year, this.month, this.width, this.cell, {this.gap = 4});

  final int year, month;
  final double width, cell, gap;

  int get days => DateTime(year, month + 1, 0).day;

  /// 1 號前面空幾格。
  int get lead => DateTime(year, month).weekday - 1;
  int get rows => ((lead + days) / 7).ceil();
  double get column => (width - gap * 6) / 7;
  double get height => rows * cell + (rows - 1) * gap;

  Rect rect(int day) {
    final i = lead + day - 1;
    return Rect.fromLTWH(
      i % 7 * (column + gap),
      i ~/ 7 * (cell + gap),
      column,
      cell,
    );
  }

  /// 這個位置是幾號；空格回傳 null。格子間的縫隙算左上那一格。
  int? dayAt(Offset p) {
    final c = (p.dx / (column + gap)).floor().clamp(0, 6);
    final r = (p.dy / (cell + gap)).floor().clamp(0, rows - 1);
    final day = r * 7 + c - lead + 1;
    return day < 1 || day > days ? null : day;
  }
}

/// 每日消費的月曆格。深淺依「有花錢的日子」排名分五級，不看金額比例。
class ApHeatmap extends StatelessWidget {
  const ApHeatmap({
    super.key,
    required this.year,
    required this.month,
    required this.daily,
    this.today,
    this.summary,
    this.hidden = false,
    this.onOpenDay,
    this.selected,
    this.onSelectDay,
    this.cellHeight = 44,
    this.state = const ApChartState.ready(),
    this.emptyText,
    this.emptyAction,
  });

  final int year, month;

  /// 每天的支出，第一個是 1 號，到今天或月底為止。
  final List<num> daily;

  /// 今天是幾號，會加外框；不是這個月就給 null。
  final int? today;
  final String? summary;
  final bool hidden;

  /// 打開某一天的明細。手指第一下看讀數，再點一次才打開；報讀軟體直接打開。
  final ValueChanged<int>? onOpenDay;

  /// 頁面記住的那一天，會一直有外框。
  final int? selected;

  /// 點了還沒選的那一天，包含還沒到的。給了以後，再點一次 [selected] 才打開明細。
  final ValueChanged<int>? onSelectDay;
  final double cellHeight;
  final ApChartState state;
  final String? emptyText;
  final Widget? emptyAction;

  num _spent(int day) => day <= daily.length ? daily[day - 1] : 0;
  String _money(num v) => hidden ? hiddenAmount : formatMoney(v);
  bool _future(int day) => day > daily.length;
  bool _opens(int day) => onOpenDay != null && !_future(day);

  void _pick(int day) {
    if (day != selected) return onSelectDay!(day);
    if (_opens(day)) onOpenDay!(day);
  }

  String _reading(int day) => _future(day)
      ? trKey('uiAppChartNotYet')
      : _spent(day) <= 0
      ? trKey('uiAppChartNoneThatDay')
      : _money(_spent(day));

  @override
  Widget build(BuildContext context) {
    final palette = ApChartTheme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final cell = math.max(cellHeight, scaler.scale(18) + 8);
    final rows = ApMonthGrid(year, month, 0, cell).height;
    final head = scaler.scale(16) + 8;
    final levels = heatLevels(daily);
    final days = DateTime(year, month + 1, 0).day;
    final number = chartText(
      context,
      ApType.sub,
      palette.text,
      FontWeight.w500,
    );

    String describe(int day) => [
      '$month 月 $day 日 週${chartDay(DateTime(year, month, day)).split('週').last}',
      if (day == today) trKey('uiAppChartToday'),
      if (_spent(day) > 0)
        '${trKey('uiAppChartExpense')} ${_reading(day)}'
      else
        _reading(day),
    ].join('，');

    return ApChartFrame(
      state: state,
      height: rows + head,
      count: onSelectDay == null ? math.min(daily.length, days) : days,
      hasData: daily.isNotEmpty,
      summary: summary,
      hidden: hidden,
      emptyText: emptyText ?? trKey('uiAppChartNoSpending'),
      emptyAction: emptyAction,
      exposePoints: false,
      onActivate: onOpenDay == null ? null : (i) => onOpenDay!(i + 1),
      onPick: onSelectDay == null ? null : (i) => _pick(i + 1),
      table: _table(),
      initial: today == null ? null : math.min(today!, daily.length) - 1,
      semanticsLabel: _describeAll(),
      title: (i) => chartDay(DateTime(year, month, i + 1)),
      readings: (i) => [(color: null, name: null, value: _reading(i + 1))],
      indexAt: (p, size) {
        final day = ApMonthGrid(
          year,
          month,
          size.width,
          cell,
        ).dayAt(p - Offset(0, head));
        if (day == null || p.dy < head) return null;
        return _future(day) && onSelectDay == null ? null : day - 1;
      },
      plot: (context, on, _) => LayoutBuilder(
        builder: (context, box) {
          final grid = ApMonthGrid(year, month, box.maxWidth, cell);
          return Stack(
            children: [
              for (var c = 0; c < 7; c++)
                Positioned(
                  left: c * (grid.column + grid.gap),
                  width: grid.column,
                  top: 0,
                  child: ExcludeSemantics(
                    child: Text(
                      '一二三四五六日'[c],
                      textAlign: TextAlign.center,
                      style: chartText(context, ApType.tiny, palette.text3),
                    ),
                  ),
                ),
              for (var day = 1; day <= grid.days; day++)
                Positioned.fromRect(
                  rect: grid.rect(day).translate(0, head),
                  child: Semantics(
                    container: true,
                    label: describe(day),
                    button: _opens(day),
                    onTap: _opens(day) ? () => onOpenDay!(day) : null,
                    excludeSemantics: true,
                    child: DecoratedBox(
                      decoration: _look(
                        palette,
                        day <= levels.length ? levels[day - 1] : null,
                        future: _future(day),
                        today: day == today,
                        selected: day == (on == null ? selected : on + 1),
                      ),
                      child: Center(
                        child: Text(
                          '$day',
                          style: day <= levels.length && levels[day - 1] != null
                              ? number
                              : number.copyWith(color: palette.text3),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// 有花錢的日子，新的在前面。
  ApChartTable? _table() {
    final rows = [
      for (var day = daily.length; day > 0; day--)
        if (_spent(day) > 0)
          [chartDay(DateTime(year, month, day)), _money(_spent(day))],
    ];
    if (rows.isEmpty) return null;
    return ApChartTable(
      columns: [trKey('uiChartDate'), trKey('uiChartAmount')],
      rows: rows,
    );
  }

  BoxDecoration _look(
    ApPalette palette,
    int? level, {
    required bool future,
    required bool today,
    required bool selected,
  }) => BoxDecoration(
    borderRadius: BorderRadius.circular(ApCorner.tag),
    color: level == null
        ? null
        : Color.lerp(palette.surface, palette.expenseChart, heatMix[level]),
    border: selected
        ? Border.all(color: palette.accentText, width: 2)
        : today
        ? Border.all(color: palette.text, width: 2)
        : level == null && !future
        // 過了但沒花錢：細框，和還沒到的日子分開
        ? Border.all(color: palette.line)
        : null,
  );

  String _describeAll() {
    final spent = daily.where((v) => v > 0).length;
    if (spent == 0) return trKey('uiAppChartNoSpending');
    var best = 0;
    for (final (i, v) in daily.indexed) {
      if (v > daily[best]) best = i;
    }
    return trKey('uiAppChartHeatSummary', {
      'month': '$month',
      'days': '$spent',
      'date': '${best + 1}',
      'amount': _money(daily[best]),
    });
  }
}
